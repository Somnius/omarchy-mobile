// SPDX-License-Identifier: MIT
#include "actionrunner.h"
#include <QDir>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QTimer>

namespace {
// One row per backend tool: how many arguments it takes, how much of its stdout is read, and when it is killed.
// A page that needs more output or more time adds its own row (or a verb in slowVerbs) instead of a case in run().
struct ToolLimits {
    int maxArgs = 3;
    qsizetype maxOutput = 4096;    // bytes of stdout read; the rest is dropped
    int timeoutMs = 20000;         // killed after this
    QHash<QString, int> slowVerbs; // first argument -> its own timeout in ms
};

const QHash<QString, ToolLimits> &toolLimits() {
    static const QHash<QString, ToolLimits> table = {
        {"display", {}},
        {"charge", {}},
        {"accessibility", {}},
        // the Apps list can be up to 64 KiB (backends/apps.sh cuts it below that)
        {"apps", {2, 65536, 20000, {}}},
        {"services", {3, 4096, 50000, {}}}, // eight units to ask, and a start waits for its service
        // A PIN change is never cut short early: omamobile-set-pin waits up to 15 s for each of passwd's
        // prompts and 60 s after the retype, and decides itself what to say when that runs out.
        {"pin", {2, 4096, 20000, {{"change", 150000}, {"check", 40000}}}},
    };
    return table;
}
} // namespace

// finished() is always emitted from the event loop, never before run() has returned its id.
void ActionRunner::post(const QString &tool, const QStringList &args, const QVariantMap &result, int id) {
    const QString verb = args.value(0);
    m_last.insert(key(tool, verb), result);
    QMetaObject::invokeMethod(this, [this, tool, verb, result, id] { emit finished(tool, result, id, verb); }, Qt::QueuedConnection);
}

// A run that was started has ended: it is no longer pending, and its result is kept for the page.
void ActionRunner::done(const QString &tool, const QStringList &args, const QVariantMap &result, int id) {
    const QString k = key(tool, args.value(0));
    if (m_pending.value(k) > 0 && --m_pending[k] <= 0) m_pending.remove(k);
    post(tool, args, result, id);
}

int ActionRunner::run(const QString &tool, const QStringList &args, const QString &input) {
    static const QRegularExpression word("\\A[a-z0-9]{1,16}\\z");
    // an app's desktop ID (org.foo.Bar, foo-bar): no slash, no leading dot or dash, no ".." (the backend checks it again
    // and only matches it against the IDs it scans; it never builds a path from it)
    static const QRegularExpression appId("\\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\\z");
    const int id = ++m_next;
    auto fail = [this, &tool, &args, id](const QString &why) { post(tool, args, {{"error", why}}, id); return id; };
    const auto row = toolLimits().constFind(tool);
    if (row == toolLimits().constEnd() || args.size() > row->maxArgs) return fail("unknown action");
    const ToolLimits &lim = *row;
    const int timeoutMs = args.isEmpty() ? lim.timeoutMs : lim.slowVerbs.value(args.first(), lim.timeoutMs);
    for (qsizetype i = 0; i < args.size(); ++i) {
        const QString &a = args.at(i);
        // apps: the verb is a word, the second argument a desktop ID
        const bool ok = (tool == "apps" && i == 1) ? appId.match(a).hasMatch() && !a.contains(QLatin1String("..")) : word.match(a).hasMatch();
        if (!ok) return fail("bad argument");
    }
    // three of omamobile-set-pin's 511 bytes at most, and their newlines
    if (input.size() > 3 * 512) return fail("input too long");
    if (!input.isEmpty() && tool != "pin") return fail("unexpected input");
    const QString &dir = m_dir;
    m_pending[key(tool, args.value(0))]++;
    auto *p = new QProcess(this);
    // What bash would read from the environment before the script runs: a startup file, exported functions, options.
    // The pin tool also gets the system's PATH only; the others keep the session's, which an app opened from the Apps
    // page is started with.
    auto env = QProcessEnvironment::systemEnvironment();
    for (const QString &name : env.keys())
        if (name.startsWith(QLatin1String("BASH_FUNC_"))) env.remove(name);
    for (const char *name : {"BASH_ENV", "ENV", "SHELLOPTS", "BASHOPTS", "CDPATH", "GLOBIGNORE"}) env.remove(QLatin1String(name));
    if (tool == "pin") env.insert("PATH", "/usr/bin:/bin:/usr/share/omarchy/bin");
    p->setProcessEnvironment(env);
    p->setProgram("/usr/bin/bash");
    p->setArguments(QStringList{"-p", dir + "/" + tool + ".sh"} + args);
    const qsizetype maxOutput = lim.maxOutput;
    connect(p, &QProcess::finished, this, [this, p, tool, args, id, maxOutput](int code, QProcess::ExitStatus st) {
        const auto raw = p->readAllStandardOutput().left(maxOutput);
        p->readAllStandardError();
        auto obj = QJsonDocument::fromJson(raw).object();
        if ((obj.isEmpty() || st != QProcess::NormalExit) && tool == "pin" && args.value(0) == "change")
            obj = QJsonObject{{"error", QStringLiteral("the change did not report back: it may or may not have changed. Try the new one first, then the old one.")}, {"unknown", true}};
        else if (obj.isEmpty() || st != QProcess::NormalExit)
            obj = QJsonObject{{"error", QStringLiteral("the backend failed (exit %1)").arg(code)}};
        done(tool, args, obj.toVariantMap(), id);
        p->deleteLater();
    });
    connect(p, &QProcess::errorOccurred, this, [this, p, tool, args, id](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) { done(tool, args, {{"error", "cannot start the backend"}}, id); p->deleteLater(); }
    });
    p->start();
    if (!input.isEmpty()) p->write(input.toUtf8());
    p->closeWriteChannel();
    QTimer::singleShot(timeoutMs, p, [p] { if (p->state() != QProcess::NotRunning) p->kill(); });
    return id;
}
