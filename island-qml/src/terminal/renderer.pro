TEMPLATE = lib
TARGET = monolith_terminal
CONFIG += staticlib c++17
QT += quick widgets network
QMAKE_CXXFLAGS += -Wno-deprecated-declarations
DEFINES += QTERMWIDGET_LIBRARY HAVE_POSIX_OPENPT HAVE_SYS_TIME_H
VENDOR = $$PWD/../../third_party/qmltermwidget
include($$VENDOR/lib.pri)
INCLUDEPATH += $$VENDOR/lib
HEADERS += $$PWD/renderer.h
SOURCES += $$PWD/renderer.cpp
