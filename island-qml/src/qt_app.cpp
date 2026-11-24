#include "qt_app.h"

#include <QApplication>
#include <QClipboard>
#include <QCoreApplication>
#include <QString>
#include <QThread>

#include <memory>

namespace {

int g_argc = 1;
char g_prog_name[] = "monolith-qml-island";
char *g_argv[] = {g_prog_name, nullptr};
std::unique_ptr<QApplication> g_app;

} // namespace

namespace monolith {

bool create_qapplication() {
    if (QCoreApplication::instance() != nullptr) {
        return true;
    }
    g_app = std::make_unique<QApplication>(g_argc, g_argv);
    return g_app != nullptr;
}

int32_t exec_qapplication() {
    return QApplication::exec();
}

void exit_qapplication(int32_t code) {
    QCoreApplication::exit(code);
}

void destroy_qapplication() {
    g_app.reset();
}

bool set_clipboard_text(rust::Str text) {
    auto *cb = QApplication::clipboard();
    if (!cb) {
        return false;
    }
    cb->setText(QString::fromUtf8(text.data(), static_cast<qsizetype>(text.size())));
    return true;
}

rust::String current_thread_id_str() {
    const QString s = QString::number(reinterpret_cast<quintptr>(QThread::currentThreadId()), 16);
    const QByteArray utf8 = s.toUtf8();
    return rust::String(utf8.constData(), static_cast<size_t>(utf8.size()));
}

} // namespace monolith
