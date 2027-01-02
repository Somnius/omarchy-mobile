// SPDX-License-Identifier: MIT
// What the PIN page's tests share: a stand-in backend, and the page in a window.
#pragma once
#include "actionrunner.h"
#include "backend.h"
#include <QFile>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTemporaryDir>
#include <QtTest>
#include <functional>
#include <memory>

// A stand-in for pin.sh that knows one secret, keeps it and the choice in files, and logs what it was asked to do
// (never the input). "refuse", "maybe" and "unsaved" as a new one give those outcomes.
inline void pinStub(const QTemporaryDir &dir, const QByteArray &type, const QByteArray &secret) {
    const auto put = [&dir](const char *name, const QByteArray &text) {
        QFile f(dir.filePath(name));
        QVERIFY(f.open(QIODevice::WriteOnly));
        f.write(text);
    };
    put("type", type); put("secret", secret); put("calls", "");
    put("pin.sh", R"SH(d=$(dirname "$0"); printf '%s\n' "$*" >> "$d/calls"
case $1 in
status) printf '{"type":"%s","hasPassword":true}\n' "$(cat "$d/type")" ;;
check) IFS= read -r a; [[ $a == "$(cat "$d/secret")" ]] && echo '{"right":true}' || echo '{"right":false}' ;;
change) IFS= read -r a; IFS= read -r b; IFS= read -r c
  [[ $a == "$(cat "$d/secret")" && $b == "$c" ]] || { printf '{"error":"no","code":"wrong","type":"%s"}\n' "$2"; exit 1; }
  case $b in
  refuse) printf '{"error":"BAD PASSWORD","code":"refused","type":"%s"}\n' "$2" ;;
  maybe?) printf '{"error":"maybe","code":"unknown","type":"%s","unknown":true}\n' "$2" ;;
  *) printf %s "$b" > "$d/secret"
    [[ $b == unsaved ]] && { printf '{"changed":true,"type":"%s","unsaved":true}\n' "$2"; exit 0; }
    printf %s "$2" > "$d/type"; printf '{"changed":true,"type":"%s"}\n' "$2" ;;
  esac ;;
esac
)SH");
}
inline QByteArray slurp(const QString &path) { QFile f(path); return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray(); }
struct PinPage {
    ActionRunner runner;
    Backend backend; // outlives the engine: the style singleton reads it until the engine goes
    QQmlEngine engine;
    QQuickWindow window;
    std::unique_ptr<QObject> page;
    QString error;
    PinPage(const QString &dir, const QString &quiet) {
        runner.setBackendDir(dir);
        backend.setBackendDir(quiet);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.rootContext()->setContextProperty("actions", &runner);
        window.resize(400, 700);
        window.show();
        open();
    }
    void open() {
        QQmlComponent component(&engine, QUrl("qrc:/PinPage.qml"));
        page.reset(component.create());
        error = component.errorString();
        if (auto *item = qobject_cast<QQuickItem *>(page.get())) { item->setParentItem(window.contentItem()); item->setSize(window.size()); }
    }
    QString text(const char *name) { return page->property(name).toString(); }
    void call(const char *name) { QMetaObject::invokeMethod(page.get(), name); }
    void begin(const char *type) { QMetaObject::invokeMethod(page.get(), "begin", Q_ARG(QVariant, QString(type))); }
    // by name; the question's own items are in the window, not in the page
    QQuickItem *item(const char *name) {
        std::function<QQuickItem *(QQuickItem *)> find = [&](QQuickItem *at) -> QQuickItem * {
            if (at->objectName() == QLatin1String(name)) return at;
            for (auto *child : at->childItems()) if (auto *hit = find(child)) return hit;
            return nullptr;
        };
        return find(window.contentItem());
    }
    void confirm() { QTRY_VERIFY_WITH_TIMEOUT(page->property("armed").toBool(), 3000); call("change"); }
    // what the Next button or Enter does with this in the field
    void enter(const QString &s) { page->findChild<QObject *>("pinEntry")->setProperty("text", s); call("submit"); }
};
