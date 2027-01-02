#include <QtTest>

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTemporaryDir>

#include "backend.h"
#include "theme.h"

class AlmanacTests : public QObject {
    Q_OBJECT

private slots:
    void pathsPointAtTheSharedCalendarData() {
        QVERIFY(Backend::eventsPath().endsWith("/omarchy/calendar-events.json"));
        QVERIFY(Backend::calendarsPath().endsWith("/omarchy/calendars.json"));
        QVERIFY(Backend::shellConfigPath().endsWith("/omarchy/shell.json"));
        QVERIFY(Backend::pluginDirectory().endsWith("/omarchy/plugins/nik.calendar"));
        QVERIFY(Backend::bundledDirectory().endsWith("/almanac/backend"));
    }

    void eventsPathFollowsXdgStateHome() {
        const QByteArray previous = qgetenv("XDG_STATE_HOME");
        qputenv("XDG_STATE_HOME", "/tmp/almanac-test-state");
        QCOMPARE(Backend::eventsPath(), QString("/tmp/almanac-test-state/omarchy/calendar-events.json"));
        if (previous.isNull())
            qunsetenv("XDG_STATE_HOME");
        else
            qputenv("XDG_STATE_HOME", previous);
    }

    void themeReadsTheThemeFileAndFallsBack() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QString path = dir.filePath("colors.toml");
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("[colors]\naccent = \"#30d158\"\nbackground = '#101617'\n");
        file.close();

        QCOMPARE(Theme::readColor(path, "accent", "#000000"), QString("#30d158"));
        QCOMPARE(Theme::readColor(path, "background", "#000000"), QString("#101617"));
        QCOMPARE(Theme::readColor(path, "foreground", "#abcdef"), QString("#abcdef"));
        QCOMPARE(Theme::readColor(dir.filePath("missing.toml"), "accent", "#123456"), QString("#123456"));
    }

    void accentForegroundPicksReadableText() {
        // The static colour maths is exercised through a real theme object.
        Theme theme(QString(), nullptr, QStringLiteral("/bin/false"));
        QVERIFY(theme.accentForeground() == "black" || theme.accentForeground() == "white");
    }

    void settingsWriteBackToTheShellEntry() {
        const QByteArray configBefore = qgetenv("XDG_CONFIG_HOME");
        const QByteArray dataBefore = qgetenv("XDG_DATA_HOME");

        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        qputenv("XDG_CONFIG_HOME", dir.filePath("config").toUtf8());
        qputenv("XDG_DATA_HOME", dir.filePath("data").toUtf8());
        QVERIFY(QDir().mkpath(dir.filePath("config/omarchy")));

        const QString shellPath = dir.filePath("config/omarchy/shell.json");
        QFile file(shellPath);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(R"({"bar":{"layout":{"left":[{"id":"omarchy.menu"}],"center":[{"id":"promaa.clock"},{"id":"nik.calendar","weekStartDay":"monday"}]}}})");
        file.close();

        {
            Backend backend;
            QCOMPARE(backend.settings().value("weekStartDay").toString(), QString("monday"));
            backend.saveSetting("weekStartDay", "sunday");
        }

        QVERIFY(file.open(QIODevice::ReadOnly));
        const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
        file.close();
        const QJsonArray center = document.object().value("bar").toObject().value("layout")
                                      .toObject().value("center").toArray();
        QCOMPARE(center.size(), 2);
        QCOMPARE(center.at(0).toObject().value("id").toString(), QString("promaa.clock"));
        QCOMPARE(center.at(1).toObject().value("id").toString(), QString("nik.calendar"));
        QCOMPARE(center.at(1).toObject().value("weekStartDay").toString(), QString("sunday"));
        QCOMPARE(document.object().value("bar").toObject().value("layout").toObject()
                     .value("left").toArray().size(), 1);

        if (configBefore.isNull())
            qunsetenv("XDG_CONFIG_HOME");
        else
            qputenv("XDG_CONFIG_HOME", configBefore);
        if (dataBefore.isNull())
            qunsetenv("XDG_DATA_HOME");
        else
            qputenv("XDG_DATA_HOME", dataBefore);
    }
};

QTEST_GUILESS_MAIN(AlmanacTests)
#include "almanac_tests.moc"
