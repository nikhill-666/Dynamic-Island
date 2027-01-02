// Almanac — the Chronica calendar, as a full desktop app.

#include <QGuiApplication>
#include <QIcon>
#include <QLocalServer>
#include <QLocalSocket>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

#include "backend.h"
#include "theme.h"
#include "translator.h"

#ifndef APP_VERSION
#define APP_VERSION "0.0.0"
#endif

namespace {

constexpr auto kServerName = "almanac";

// Bring the window of an already-running Almanac forward. On Wayland the
// compositor, not the app, owns activation, so the second launch asks
// Hyprland to focus the existing class instead of stacking a twin window.
void focusRunningInstance() {
    QProcess::startDetached(QStringLiteral("hyprctl"),
                            {QStringLiteral("eval"),
                             QStringLiteral("hl.dispatch(hl.dsp.focus({ window = \"class:almanac\" }))")});
}

} // namespace

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("almanac");
    app.setApplicationDisplayName("Almanac");
    app.setApplicationVersion(QStringLiteral(APP_VERSION));

    // Matches almanac.desktop, so the compositor (Wayland app id) and the
    // launcher pick up the installed icon.
    app.setDesktopFileName("almanac");
    app.setWindowIcon(QIcon::fromTheme("almanac"));

    // One window per desktop: a second launch from the bar button brings the
    // open app forward instead of opening a second copy of the same month.
    {
        QLocalSocket probe;
        probe.connectToServer(kServerName);
        if (probe.waitForConnected(200)) {
            probe.write("raise\n");
            probe.flush();
            probe.waitForBytesWritten(200);
            return 0;
        }
    }
    QLocalServer::removeServer(kServerName);
    QLocalServer server;
    server.listen(kServerName);

    QQuickStyle::setStyle("Material");

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend;

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("appVersion", app.applicationVersion());

    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    QObject::connect(&server, &QLocalServer::newConnection, &app, [&server] {
        while (QLocalSocket *socket = server.nextPendingConnection()) {
            QObject::connect(socket, &QLocalSocket::disconnected, socket, &QLocalSocket::deleteLater);
            socket->readAll();
            socket->disconnectFromServer();
            focusRunningInstance();
        }
    });

    // A normal Hyprland toplevel, opened maximised so the month grid and the
    // agenda rail both get the room they were designed for. The compositor
    // still owns it: Super+Q closes it, dragging the header floats it.
    if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first())) {
        window->showMaximized();
        // showMaximized() is only a hint on Wayland and a tiled Hyprland
        // window ignores it. Ask for the compositor's own maximised state
        // (mode 1: fills the workspace, keeps the bar) once the window is up.
        // Other compositors simply ignore the call.
        QTimer::singleShot(250, [] {
            QProcess::startDetached(
                QStringLiteral("hyprctl"),
                {QStringLiteral("eval"),
                 QStringLiteral("hl.dispatch(hl.dsp.window.fullscreen({ mode = \"maximized\", "
                                "action = \"set\", window = \"class:almanac\" }))")});
        });
    }

    return app.exec();
}
