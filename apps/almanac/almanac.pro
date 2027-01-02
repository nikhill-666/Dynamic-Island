QT += core gui qml quick quickcontrols2 dbus network

CONFIG += c++17 release
TARGET = almanac
TEMPLATE = app

# One version for both the app and the Arch package.
APP_VERSION = $$cat($$PWD/VERSION, lines)
DEFINES += APP_VERSION=\\\"$$APP_VERSION\\\"

HEADERS += \
    src/backend.h \
    src/theme.h \
    src/translator.h

SOURCES += \
    src/main.cpp \
    src/backend.cpp \
    src/theme.cpp \
    src/translator.cpp

RESOURCES += src/resources.qrc
