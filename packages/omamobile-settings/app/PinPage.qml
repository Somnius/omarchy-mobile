// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import "."
// Change the PIN or password, or go from one to the other (backends/pin.sh). One thing per screen: the current one,
// checked at once, the new one, the new one again, then a question in the middle of the screen. Nothing is changed
// before its "Change now".
Item {
    id: page
    objectName: "pinPage"
    // start, current, new, again, working, result
    property string step: "start"
    property bool asking: false         // the question is up
    property string type: ""            // how the phone unlocks now: pin or password, "" until it is known
    property string newType: ""
    property string baseText: qsTr("Checking this phone...")
    property string cur: ""
    property string next: ""
    property string problem: ""         // under the field
    property bool checking: false
    property bool shown: false
    property bool letters: false        // the keyboard for the field: letters or digits
    property bool armed: false          // the question takes a "Change now": not from the tap that opened it
    property int statusId: -1
    property int checkId: -1
    // the result
    property string outcome: ""         // changed, unsaved, wrong, refused, unknown, failed
    property string detail: ""
    // After an unknown outcome passwd may still be running: no second change for a minute, as set-pin's own page does.
    property int waitLeft: actions.held("pin")
    readonly property bool canGoBack: asking || step === "current" || step === "new" || step === "again"
    readonly property bool newIsPin: newType === "pin"
    readonly property real side: 14

    function forget() { cur = ""; next = ""; entry.text = ""; shown = false }
    function toStart() { forget(); asking = false; checking = false; checkId = -1; problem = ""; step = "start" }
    function go(to) { entry.text = ""; shown = false; problem = ""; step = to; letters = (to === "current" ? type : newType) === "password"; flick.contentY = 0; entry.forceActiveFocus() }
    function goBack() {
        if (asking) { asking = false; go("again") }
        else if (step === "again") { next = ""; go("new") }
        else if (step === "new") { cur = ""; next = ""; go("current") }
        else toStart()
    }
    function begin(to) { newType = to; outcome = ""; detail = ""; cur = ""; next = ""; go("current") }
    // the same rules as omamobile-set-pin, which checks them again
    function newProblem(s) {
        if (newIsPin) {
            if (/[^0-9]/.test(s)) return qsTr("Use digits only.")
            if (s.length < 4) return qsTr("Use at least 4 digits.")
        } else {
            if (/[^ -~]/.test(s)) return qsTr("Use letters A to Z, digits and symbols. Others may not be on the lock screen's keyboard.")
            if (s.length < 6) return qsTr("Use at least 6 characters.")
        }
        if (s.length > 511) return qsTr("That is too long: at most 511.")
        if (s === cur) return qsTr("That is the one you use now. Choose a different one.")
        return ""
    }
    function submit() {
        if (checking || asking) return
        const s = entry.text
        if (step === "current") {
            if (s === "") { problem = type === "pin" ? qsTr("Type your current PIN.") : qsTr("Type your current password."); return }
            if (/[\n\r]/.test(s)) { problem = qsTr("That is not right. Try again. Nothing was changed."); return }
            cur = s; problem = ""; checking = true
            checkId = actions.run("pin", ["check"], s + "\n")
        } else if (step === "new") {
            problem = newProblem(s)
            if (problem === "") { next = s; go("again") }
        } else if (step === "again") {
            if (s !== next) { entry.text = ""; problem = newIsPin ? qsTr("The PINs don't match. Try again.") : qsTr("The passwords don't match. Try again."); return }
            entry.text = ""; shown = false; problem = ""
            entry.focus = false; Qt.inputMethod.hide()
            armed = false; arm.restart()
            asking = true
        }
    }
    function change() {
        if (!asking || !armed) return
        asking = false
        step = "working"
        actions.run("pin", ["change", newType], cur + "\n" + next + "\n" + next + "\n")
        forget()
    }
    function applyCheck(r) {
        if (!checking) return
        checking = false
        if (r.right === true) { go("new"); return }
        entry.text = ""; cur = ""
        problem = r.right === false ? (type === "pin" ? qsTr("Wrong PIN. Try again. Nothing was changed.") : qsTr("Wrong password. Try again. Nothing was changed."))
                                    : qsTr("Could not check it. Nothing was changed.") + (r.error ? "\n" + r.error : "")
    }
    function applyResult(r) {
        if (r.type === "pin" || r.type === "password") newType = r.type
        if (r.changed === true) {
            outcome = r.unsaved === true ? "unsaved" : "changed"
            if (r.unsaved !== true) type = newType
        } else outcome = r.unknown === true ? "unknown" : r.code === "wrong" ? "wrong" : r.code === "refused" ? "refused" : "failed"
        detail = r.changed === true ? "" : (r.error || "")
        if (outcome === "unknown") { actions.hold("pin", 60); waitLeft = 60 }
        step = "result"
    }
    // Only an answer that names how the phone unlocks, with one set, offers a change.
    function applyStatus(r) {
        type = ""
        if (r.error) { baseText = qsTr("Cannot tell how this phone unlocks."); return }
        if (r.hasPassword === false) { baseText = qsTr("This phone has no PIN yet. Set one with PIN in the System menu."); return }
        if ((r.type !== "pin" && r.type !== "password") || r.hasPassword !== true) { baseText = qsTr("Cannot tell how this phone unlocks."); return }
        baseText = ""
        type = r.type
    }
    readonly property string resultTitle: {
        switch (outcome) {
        case "changed": return newIsPin ? qsTr("PIN changed") : qsTr("Password changed")
        case "unsaved": return qsTr("Changed, with one thing missing")
        case "unknown": return qsTr("Not sure if it changed")
        default: return qsTr("Not changed")
        }
    }
    readonly property string resultText: {
        switch (outcome) {
        case "changed": return newIsPin ? qsTr("Use the new PIN from now on. The old one no longer works.") : qsTr("Use the new password from now on. The old one no longer works.")
        case "unsaved": return qsTr("The new one works from now on, the old one doesn't. The phone could not save which keyboard to show: on the lock screen, 123 or ABC switches it.")
        case "unknown": return qsTr("The phone did not confirm the change. Wait a minute. If it asks, try the new one first, then the old one. On the lock screen, 123 or ABC switches the keyboard.")
        case "wrong": return qsTr("The current one was not accepted. Your old one still works.")
        case "refused": return qsTr("The phone did not take the new one. Your old one still works.")
        default: return qsTr("Your old one still works.")
        }
    }

    Connections {
        target: actions
        function onFinished(tool, r, id, verb) {
            if (tool !== "pin") return
            actions.takeLastResult("pin", verb)
            if (verb === "status") { if (id === page.statusId) page.applyStatus(r) }
            else if (verb === "check") { if (id === page.checkId) page.applyCheck(r) }
            // the change: its own, or the one that was still running when the page was opened again
            else if (verb === "change") { page.forget(); page.applyResult(r); page.statusId = actions.run("pin", ["status"]) }
        }
    }
    Component.onCompleted: {
        statusId = actions.run("pin", ["status"])
        if (actions.pending("pin", "change")) { step = "working"; return }
        const last = actions.takeLastResult("pin", "change")
        if (last.changed !== undefined || last.error !== undefined) applyResult(last)
    }
    Component.onDestruction: page.forget()
    Timer { id: arm; interval: 1000; onTriggered: page.armed = true }
    Timer { interval: 1000; repeat: true; running: page.waitLeft > 0; onTriggered: page.waitLeft-- }
    // What was typed doesn't stay: gone after two minutes without a key, or ten seconds after something else took over.
    // By the clock, not by a timer's length: timers stand still while the phone sleeps. A clock that was set counts as gone.
    property real lastKey: 0
    property real awaySince: 0
    onCanGoBackChanged: { lastKey = Date.now(); awaySince = 0 }
    function tidy() {
        if (!canGoBack) return
        const now = Date.now(), away = Qt.application.state !== Qt.ApplicationActive
        if (away && !awaySince) awaySince = now
        if (Math.abs(now - lastKey) >= 120000 || (awaySince && Math.abs(now - awaySince) >= 10000)) toStart()
        else if (!away) awaySince = 0
    }
    Timer { interval: 1000; repeat: true; running: page.canGoBack; onTriggered: page.tidy() }
    Connections { target: Qt.application; function onStateChanged() { page.tidy() } }

    component Words: SettingsLabel { color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true }
    component Wide: SettingsButton { Layout.fillWidth: true; Layout.preferredHeight: Math.max(56, contentMinimumHeight) }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width; contentHeight: column.implicitHeight; clip: true
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: column
            width: parent.width
            spacing: page.side

            ColumnLayout {
                visible: page.step === "start"
                Layout.fillWidth: true; spacing: page.side
                Words { objectName: "pinBase"; visible: text !== ""; text: page.baseText }
                Words {
                    visible: page.type !== ""
                    text: page.type === "pin" ? qsTr("This phone unlocks with a PIN. It opens the lock screen, approves updates and is your password for sudo in the terminal.")
                                              : qsTr("This phone unlocks with a password. It opens the lock screen, approves updates and is what sudo asks for in the terminal.")
                }
                Rectangle {
                    visible: page.type !== ""
                    Layout.fillWidth: true
                    implicitHeight: card.implicitHeight + 28
                    radius: SettingsStyle.radius(width, height)
                    color: SettingsStyle.fill("normal")
                    border.width: 1; border.color: SettingsStyle.warning
                    ColumnLayout {
                        id: card
                        x: 14; y: 14; width: parent.width - 28; spacing: 6
                        Words { text: qsTr("Don't forget it"); font.weight: Font.DemiBold; font.pixelSize: SettingsStyle.fontPx(17) }
                        Words { text: qsTr("The phone cannot show or reset it. Choose one you will remember, or keep a note of it somewhere safe.") }
                    }
                }
                Words { visible: page.type !== "" && page.waitLeft > 0; text: qsTr("The last change was not confirmed. You can try again in %1 s. Until then try the new one first, then the old one.").arg(page.waitLeft) }
                Wide { objectName: "pinSame"; visible: page.type !== ""; enabled: page.waitLeft === 0; text: page.type === "pin" ? qsTr("Change PIN") : qsTr("Change password"); onClicked: page.begin(page.type) }
                Wide { objectName: "pinOther"; visible: page.type !== ""; enabled: page.waitLeft === 0; text: page.type === "pin" ? qsTr("Use a password instead") : qsTr("Use a PIN instead"); onClicked: page.begin(page.type === "pin" ? "password" : "pin") }
            }

            ColumnLayout {
                visible: page.step === "current" || page.step === "new" || page.step === "again"
                Layout.fillWidth: true; spacing: page.side
                SettingsLabel { text: page.step === "current" ? qsTr("Step 1 of 3") : page.step === "new" ? qsTr("Step 2 of 3") : qsTr("Step 3 of 3"); color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13) }
                Words {
                    objectName: "pinLabel"
                    font.pixelSize: SettingsStyle.fontPx(20); font.weight: Font.DemiBold
                    text: page.step === "current" ? (page.type === "pin" ? qsTr("Current PIN") : qsTr("Current password"))
                        : page.step === "new" ? (page.newIsPin ? qsTr("New PIN") : qsTr("New password"))
                        : (page.newIsPin ? qsTr("New PIN again") : qsTr("New password again"))
                }
                Words {
                    visible: page.step === "new"; color: backend.muted
                    text: page.newIsPin ? qsTr("At least 4 digits. 6 or more is harder to guess.") : qsTr("At least 6 characters: letters A to Z, digits and symbols.")
                }
                SettingsTextField {
                    id: entry
                    objectName: "pinEntry"
                    Layout.fillWidth: true; Layout.preferredHeight: 56
                    readOnly: page.checking
                    echoMode: page.shown ? TextInput.Normal : TextInput.Password
                    inputMethodHints: !page.letters ? Qt.ImhDigitsOnly | Qt.ImhSensitiveData : Qt.ImhSensitiveData | Qt.ImhPreferLatin | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    Accessible.name: page.step === "current" ? qsTr("Current PIN or password") : qsTr("New PIN or password")
                    onTextEdited: { page.problem = ""; page.lastKey = Date.now() }
                    onAccepted: page.submit()
                }
                Words { objectName: "pinProblem"; visible: text !== ""; text: page.problem; font.weight: Font.DemiBold }
                RowLayout {
                    Layout.fillWidth: true; spacing: page.side
                    Wide { objectName: "pinShow"; visible: page.letters; text: page.shown ? qsTr("Hide") : qsTr("Show"); onClicked: { page.shown = !page.shown; entry.forceActiveFocus() } }
                    // what the phone noted and what it really has can differ (passwd in a terminal)
                    Wide { objectName: "pinKeys"; visible: page.step === "current" && page.type === "pin"; text: page.letters ? qsTr("123") : qsTr("ABC"); onClicked: { page.letters = !page.letters; page.shown = false; entry.forceActiveFocus() } }
                    Wide { objectName: "pinNext"; enabled: !page.checking; text: page.checking ? qsTr("Checking...") : qsTr("Next"); onClicked: page.submit() }
                }
            }

            ColumnLayout {
                visible: page.step === "working"
                Layout.fillWidth: true; spacing: page.side
                Words { text: qsTr("Changing it..."); font.pixelSize: SettingsStyle.fontPx(20); font.weight: Font.DemiBold }
                Words { text: qsTr("Keep Settings open until this is done. Don't start another change.") }
            }

            ColumnLayout {
                visible: page.step === "result"
                Layout.fillWidth: true; spacing: page.side
                Words { objectName: "pinResult"; text: page.resultTitle; font.pixelSize: SettingsStyle.fontPx(24); font.weight: Font.DemiBold }
                Words { text: page.resultText; font.pixelSize: SettingsStyle.fontPx(17) }
                Words { objectName: "pinDetail"; visible: text !== ""; text: page.detail; color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13) }
                Wide { objectName: "pinDone"; enabled: page.waitLeft === 0; text: page.waitLeft > 0 ? qsTr("Wait %1 s").arg(page.waitLeft) : qsTr("OK"); onClicked: page.toStart() }
            }
        }
    }

    // The question: in the middle of the whole window, what changes first, and the safe button big.
    Rectangle {
        id: question
        objectName: "pinQuestion"
        readonly property bool flat: width > height
        visible: page.asking
        parent: page.Window.contentItem ? page.Window.contentItem : page
        anchors.fill: parent
        z: 100
        color: Qt.rgba(SettingsStyle.background.r, SettingsStyle.background.g, SettingsStyle.background.b, .92)
        MouseArea { anchors.fill: parent; onWheel: wheel => wheel.accepted = true } // nothing behind it takes a tap
        Flickable {
            anchors.centerIn: parent
            width: Math.min(parent.width - 32, question.flat ? 760 : 420); height: Math.min(parent.height - 32, box.implicitHeight + 40)
            contentWidth: width; contentHeight: box.implicitHeight + 40; clip: true
            boundsBehavior: Flickable.StopAtBounds
            Rectangle {
                width: parent.width; height: box.implicitHeight + 40
                radius: SettingsStyle.radius(width, height)
                color: SettingsStyle.background
                border.width: 2; border.color: SettingsStyle.warning
                ColumnLayout {
                    id: box
                    x: 20; y: 20; width: parent.width - 40; spacing: 16
                    Words {
                        objectName: "pinQuestionTitle"
                        text: (page.type === "pin" ? qsTr("Your PIN stops working.") : qsTr("Your password stops working.")) + " " + (page.newIsPin ? qsTr("From now on the phone asks for the new PIN.") : qsTr("From now on the phone asks for the new password."))
                        font.pixelSize: SettingsStyle.fontPx(22); font.weight: Font.DemiBold
                    }
                    Words { text: qsTr("If you forget it, the phone cannot show or reset it."); font.pixelSize: SettingsStyle.fontPx(17) }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: question.flat ? 2 : 1; columnSpacing: 16; rowSpacing: 16
                        Wide { objectName: "pinCancel"; Layout.preferredHeight: Math.max(72, contentMinimumHeight); highlighted: true; font.pixelSize: SettingsStyle.fontPx(20); text: qsTr("Keep the old one"); onClicked: page.toStart() }
                        Wide { objectName: "pinConfirm"; enabled: page.armed; text: qsTr("Change now"); onClicked: page.change() }
                    }
                }
            }
        }
    }
}
