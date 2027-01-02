#include "backend.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QJsonValue>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

namespace {

QString stateDirectory() {
    const QString xdg = qEnvironmentVariable("XDG_STATE_HOME");
    return (xdg.isEmpty() ? QDir::homePath() + "/.local/state" : xdg) + "/omarchy";
}

QString configDirectory() {
    const QString xdg = qEnvironmentVariable("XDG_CONFIG_HOME");
    return (xdg.isEmpty() ? QDir::homePath() + "/.config" : xdg) + "/omarchy";
}

QString shellQuote(QString value) {
    value.replace("'", "'\\''");
    return "'" + value + "'";
}

QByteArray readFile(const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return file.readAll();
}

} // namespace

QString Backend::eventsPath() { return stateDirectory() + "/calendar-events.json"; }
QString Backend::calendarsPath() { return configDirectory() + "/calendars.json"; }
QString Backend::shellConfigPath() { return configDirectory() + "/shell.json"; }
QString Backend::pluginDirectory() { return configDirectory() + "/plugins/nik.calendar"; }
QString Backend::bundledDirectory() {
    const QString xdg = qEnvironmentVariable("XDG_DATA_HOME");
    return (xdg.isEmpty() ? QDir::homePath() + "/.local/share" : xdg) + "/almanac/backend";
}

namespace {

bool extractResource(const QString &resource, const QString &target) {
    QFile source(resource);
    if (!source.open(QIODevice::ReadOnly))
        return false;
    const QByteArray data = source.readAll();

    QFile existing(target);
    if (existing.open(QIODevice::ReadOnly) && existing.readAll() == data)
        return true;

    QDir().mkpath(QFileInfo(target).absolutePath());
    QSaveFile out(target);
    if (!out.open(QIODevice::WriteOnly))
        return false;
    out.write(data);
    if (!out.commit())
        return false;
    QFile::setPermissions(target, QFileDevice::ReadOwner | QFileDevice::WriteOwner
                                      | QFileDevice::ExeOwner);
    return true;
}

} // namespace

Backend::Backend(QObject *parent)
    : QObject(parent) {
    m_pollTimer.setInterval(3000);
    connect(&m_pollTimer, &QTimer::timeout, this, [this] {
        readEvents();
        readCalendars();
        readSettings();
    });

    m_restartTimer.setSingleShot(true);
    connect(&m_restartTimer, &QTimer::timeout, this, &Backend::startProcess);

    connect(&m_process, &QProcess::readyReadStandardOutput, this, [this] {
        m_stdoutBuffer += m_process.readAllStandardOutput();
        int newline = -1;
        while ((newline = m_stdoutBuffer.indexOf('\n')) >= 0) {
            const QByteArray line = m_stdoutBuffer.left(newline);
            m_stdoutBuffer.remove(0, newline + 1);
            if (!line.trimmed().isEmpty())
                handleLine(line);
        }
    });
    connect(&m_process, &QProcess::readyReadStandardError, this, [this] {
        const QByteArray err = m_process.readAllStandardError().trimmed();
        if (!err.isEmpty())
            setError(QString::fromUtf8(err));
    });
    connect(&m_process, &QProcess::started, this, [this] {
        setError(QString());
        flushQueue();
    });
    connect(&m_process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this](int, QProcess::ExitStatus) {
                if (m_quitting)
                    return;
                const QString message = tr("The calendar backend stopped. Restarting…");
                setError(message);
                failPending(message);
                m_restartTimer.start();
            });
    connect(&m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (m_quitting || error == QProcess::Crashed)
            return;
        setError(tr("Could not start the calendar backend: %1").arg(m_process.errorString()));
        m_restartTimer.start();
    });

    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this,
            [this](const QString &) { QTimer::singleShot(150, this, [this] { reloadAll(); }); });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this,
            [this](const QString &) { QTimer::singleShot(150, this, [this] { reloadAll(); }); });

    resolveScript();
    readEvents();
    readCalendars();
    readSettings();
    watchFiles();
    m_pollTimer.start();
    startProcess();
}

Backend::~Backend() {
    m_quitting = true;
    stopProcess();
}

bool Backend::scriptFound() const { return !m_scriptPath.isEmpty() && QFileInfo::exists(m_scriptPath); }

void Backend::resolveScript() {
    // Prefer the calendar plugin's own backend so a plugin update is picked
    // up without rebuilding the app; fall back to the copy compiled into the
    // binary, so the app still works on a machine without the bar plugin.
    const QString plugin = pluginDirectory() + "/fetch-events.py";
    if (QFileInfo::exists(plugin)) {
        m_scriptDir = pluginDirectory();
    } else {
        const QString dir = bundledDirectory();
        const QStringList names = {"fetch-events.py", "setup.py", "google-auth.py"};
        for (const QString &name : names)
            extractResource(":/backend/" + name, dir + "/" + name);
        m_scriptDir = dir;
    }
    m_scriptPath = m_scriptDir + "/fetch-events.py";
    emit scriptPathChanged();
}

void Backend::watchFiles() {
    const QStringList paths = {
        eventsPath(),
        calendarsPath(),
        shellConfigPath(),
        QFileInfo(eventsPath()).absolutePath(),
        QFileInfo(calendarsPath()).absolutePath(),
    };
    for (const QString &path : paths) {
        if (!path.isEmpty() && QFileInfo::exists(path) && !m_watcher.files().contains(path)
            && !m_watcher.directories().contains(path))
            m_watcher.addPath(path);
    }
}

void Backend::reloadAll() {
    readEvents();
    readCalendars();
    readSettings();
    watchFiles();
}

void Backend::readEvents() {
    const QByteArray raw = readFile(eventsPath());
    const QString text = QString::fromUtf8(raw);
    if (text == m_eventsText)
        return;
    m_eventsText = text;
    emit eventsTextChanged();
}

void Backend::readCalendars() {
    const QByteArray raw = readFile(calendarsPath());
    const QString text = QString::fromUtf8(raw);
    if (text == m_calendarsText)
        return;
    m_calendarsText = text;
    emit calendarsTextChanged();
}

void Backend::readSettings() {
    const QByteArray raw = readFile(shellConfigPath());
    QJsonParseError error{};
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject())
        return;

    const QJsonObject layout = doc.object().value("bar").toObject().value("layout").toObject();
    QVariantMap found;
    bool foundEntry = false;
    for (auto section = layout.begin(); section != layout.end() && !foundEntry; ++section) {
        const QJsonArray entries = section.value().toArray();
        for (const QJsonValue &value : entries) {
            const QJsonObject entry = value.toObject();
            if (entry.value("id").toString() != "nik.calendar")
                continue;
            found = entry.toVariantMap();
            found.remove("id");
            foundEntry = true;
            break;
        }
    }
    if (found == m_settings)
        return;
    m_settings = found;
    emit settingsChanged();
}

void Backend::writeSettings(const QJsonObject &entry) {
    QFile file(shellConfigPath());
    if (!file.open(QIODevice::ReadOnly)) {
        setError(tr("Could not read %1").arg(shellConfigPath()));
        return;
    }
    const QByteArray raw = file.readAll();
    file.close();

    QJsonParseError error{};
    QJsonDocument doc = QJsonDocument::fromJson(raw, &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject()) {
        setError(tr("Could not parse %1: %2").arg(shellConfigPath(), error.errorString()));
        return;
    }

    QJsonObject root = doc.object();
    QJsonObject bar = root.value("bar").toObject();
    QJsonObject layout = bar.value("layout").toObject();
    bool found = false;
    for (auto section = layout.begin(); section != layout.end(); ++section) {
        QJsonArray entries = section.value().toArray();
        for (int i = 0; i < entries.size(); ++i) {
            QJsonObject item = entries.at(i).toObject();
            if (item.value("id").toString() != "nik.calendar")
                continue;
            item = entry;
            item["id"] = QStringLiteral("nik.calendar");
            entries.replace(i, item);
            found = true;
            break;
        }
        if (found) {
            section.value() = entries;
            break;
        }
    }
    if (!found) {
        QJsonArray center = layout.value("center").toArray();
        QJsonObject item = entry;
        item["id"] = QStringLiteral("nik.calendar");
        center.append(item);
        layout["center"] = center;
    }
    bar["layout"] = layout;
    root["bar"] = bar;

    QSaveFile out(shellConfigPath());
    if (!out.open(QIODevice::WriteOnly)) {
        setError(tr("Could not write %1").arg(shellConfigPath()));
        return;
    }
    out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    if (!out.commit()) {
        setError(tr("Could not save %1").arg(shellConfigPath()));
        return;
    }
    readSettings();
}

void Backend::saveSetting(const QString &key, const QVariant &value) {
    if (key.isEmpty() || key == "id")
        return;
    QJsonObject entry;
    for (auto it = m_settings.begin(); it != m_settings.end(); ++it)
        entry[it.key()] = QJsonValue::fromVariant(it.value());
    entry[key] = QJsonValue::fromVariant(value);
    writeSettings(entry);
}

void Backend::saveSettings(const QVariantMap &values) {
    QJsonObject entry;
    for (auto it = m_settings.begin(); it != m_settings.end(); ++it)
        entry[it.key()] = QJsonValue::fromVariant(it.value());
    for (auto it = values.begin(); it != values.end(); ++it) {
        if (it.key() == "id")
            continue;
        entry[it.key()] = QJsonValue::fromVariant(it.value());
    }
    writeSettings(entry);
}

void Backend::setError(const QString &message) {
    if (message == m_lastError)
        return;
    m_lastError = message;
    emit lastErrorChanged();
}

void Backend::failPending(const QString &message) {
    if (m_pending.isEmpty())
        return;
    const bool syncWasPending = m_pending.values().contains(QStringLiteral("sync"));
    const auto ids = m_pending.keys();
    m_pending.clear();
    const QString payload = QString::fromUtf8(
        QJsonDocument(QJsonObject{{"status", "error"}, {"message", message}})
            .toJson(QJsonDocument::Compact));
    for (int id : ids)
        emit response(id, payload);
    if (syncWasPending)
        emit syncFinished(false);
}

void Backend::startProcess() {
    if (m_quitting)
        return;
    resolveScript();
    if (!scriptFound()) {
        setError(tr("The calendar backend is missing: %1").arg(m_scriptPath));
        failPending(m_lastError);
        return;
    }
    if (m_process.state() != QProcess::NotRunning)
        return;

    m_process.setWorkingDirectory(m_scriptDir);
    m_process.setProgram(QStringLiteral("python3"));
    m_process.setArguments({m_scriptPath, QStringLiteral("--serve")});
    m_process.start();
}

void Backend::stopProcess() {
    if (m_process.state() == QProcess::NotRunning)
        return;
    m_process.closeWriteChannel();
    if (!m_process.waitForFinished(1500))
        m_process.kill();
}

void Backend::flushQueue() {
    if (m_process.state() != QProcess::Running)
        return;
    for (const QByteArray &line : m_queue)
        m_process.write(line);
    m_queue.clear();
    m_process.waitForBytesWritten(0);
}

int Backend::call(const QString &cmd, const QString &payloadJson) {
    const int id = m_nextId++;
    QJsonObject request;
    request["id"] = id;
    request["cmd"] = cmd;

    QJsonParseError error{};
    const QJsonDocument payload = QJsonDocument::fromJson(payloadJson.toUtf8(), &error);
    request["payload"] = (error.error == QJsonParseError::NoError && !payload.isNull())
                             ? QJsonValue(payload.isObject() ? QJsonValue(payload.object())
                                                             : QJsonValue(payload.array()))
                             : QJsonValue(QJsonValue::Null);

    const QByteArray line = QJsonDocument(request).toJson(QJsonDocument::Compact) + '\n';
    m_pending.insert(id, cmd);

    if (m_process.state() == QProcess::Running) {
        m_process.write(line);
        m_process.waitForBytesWritten(0);
    } else {
        m_queue.append(line);
        if (m_process.state() == QProcess::NotRunning)
            startProcess();
    }
    return id;
}

void Backend::handleLine(const QByteArray &line) {
    QJsonParseError error{};
    const QJsonDocument doc = QJsonDocument::fromJson(line, &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject()) {
        setError(QString::fromUtf8(line).trimmed());
        return;
    }

    const QJsonObject object = doc.object();
    const int id = object.value("id").toInt(-1);
    const QJsonValue result = object.value("result");
    const QJsonObject resultObject = result.toObject();
    const bool ok = resultObject.value("status").toString() == "success";
    const QString cmd = m_pending.take(id);

    emit response(id, QString::fromUtf8(
                         QJsonDocument(resultObject.isEmpty() ? QJsonObject{{"status", "error"}} : resultObject)
                             .toJson(QJsonDocument::Compact)));
    if (cmd == "sync")
        emit syncFinished(ok);
}

void Backend::copyToClipboard(const QString &text) {
    if (QClipboard *clipboard = QGuiApplication::clipboard())
        clipboard->setText(text);
}

void Backend::openUrl(const QString &url) {
    QDesktopServices::openUrl(QUrl(url));
}

void Backend::openSetup(const QString &provider) {
    static const QStringList allowed = {"google", "icloud", "jmap", "caldav", "ics", "local", "reconnect"};
    if (!allowed.contains(provider))
        return;
    const QString command = QStringLiteral("python3 %1 %2")
                                .arg(shellQuote(m_scriptDir + "/setup.py"), shellQuote(provider));
    QProcess::startDetached(QStringLiteral("omarchy-launch-floating-terminal-with-presentation"),
                            {command});
}

void Backend::quit() {
    m_quitting = true;
    stopProcess();
    QCoreApplication::quit();
}
