#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

// Almanac's link to the calendar data and to the Chronica backend that keeps
// it in sync. Reads the same files the bar widget reads, and talks to
// fetch-events.py --serve over the same one-JSON-line-per-request protocol,
// so the app and the bar always agree about what exists and what changed.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString eventsText READ eventsText NOTIFY eventsTextChanged)
    Q_PROPERTY(QString calendarsText READ calendarsText NOTIFY calendarsTextChanged)
    Q_PROPERTY(QVariantMap settings READ settings NOTIFY settingsChanged)
    Q_PROPERTY(QString scriptPath READ scriptPath NOTIFY scriptPathChanged)
    Q_PROPERTY(bool scriptFound READ scriptFound NOTIFY scriptPathChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)

public:
    explicit Backend(QObject *parent = nullptr);
    ~Backend() override;

    QString eventsText() const { return m_eventsText; }
    QString calendarsText() const { return m_calendarsText; }
    QVariantMap settings() const { return m_settings; }
    QString scriptPath() const { return m_scriptPath; }
    bool scriptFound() const;
    QString lastError() const { return m_lastError; }

    // Sends one request to the backend process and returns its id. The
    // answer arrives as response(id, resultJson) — resultJson is the JSON
    // text of the backend's "result" object.
    Q_INVOKABLE int call(const QString &cmd, const QString &payloadJson = QString());

    Q_INVOKABLE void saveSetting(const QString &key, const QVariant &value);
    Q_INVOKABLE void saveSettings(const QVariantMap &values);
    Q_INVOKABLE void reloadAll();

    Q_INVOKABLE void copyToClipboard(const QString &text);
    Q_INVOKABLE void openUrl(const QString &url);
    Q_INVOKABLE void openSetup(const QString &provider);
    Q_INVOKABLE void quit();

    static QString eventsPath();
    static QString calendarsPath();
    static QString shellConfigPath();
    static QString pluginDirectory();
    static QString bundledDirectory();

signals:
    void eventsTextChanged();
    void calendarsTextChanged();
    void settingsChanged();
    void scriptPathChanged();
    void lastErrorChanged();
    void response(int id, const QString &resultJson);
    void syncFinished(bool ok);

private:
    void resolveScript();
    void startProcess();
    void stopProcess();
    void flushQueue();
    void handleLine(const QByteArray &line);
    void failPending(const QString &message);
    void readEvents();
    void readCalendars();
    void readSettings();
    void writeSettings(const QJsonObject &entry);
    void watchFiles();
    void setError(const QString &message);

    QFileSystemWatcher m_watcher;
    QProcess m_process;
    QTimer m_restartTimer;
    QTimer m_pollTimer;
    QByteArray m_stdoutBuffer;
    QList<QByteArray> m_queue;
    QHash<int, QString> m_pending;
    QString m_eventsText;
    QString m_calendarsText;
    QVariantMap m_settings;
    QString m_scriptPath;
    QString m_scriptDir;
    QString m_lastError;
    int m_nextId = 1;
    bool m_quitting = false;
};
