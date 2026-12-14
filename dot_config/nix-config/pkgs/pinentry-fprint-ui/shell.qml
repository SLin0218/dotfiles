import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    // 状态: "scanning" | "success" | "error"
    property string uiState: "scanning"
    property string statusText: "请轻触指纹传感器以解锁密钥"
    property string descText: parseSubtitle(Quickshell.env("FPRINT_PROMPT_DESC") || "")
    property int attempt: 1
    property int maxAttempts: 2
    property bool finished: false
    property bool matchedInCurrentRun: false
    property string pendingResult: "FALLBACK"

    function parseSubtitle(desc) {
        if (!desc)
            return "使用已保存的钥匙串凭证解锁 GPG 私钥";
        var lines = desc.split(/\r?\n/);
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim();
            if (line.indexOf("<") !== -1 && line.indexOf(">") !== -1)
                return line.replace(/^"+|"+$/g, "");
            if (line.length > 2 && line.startsWith("\"") && line.endsWith("\""))
                return line.slice(1, -1);
        }
        for (var j = 0; j < lines.length; j++) {
            var first = lines[j].trim();
            if (first.length > 0)
                return first.length > 64 ? first.slice(0, 64) + "..." : first;
        }
        return "使用已保存的钥匙串凭证解锁 GPG 私钥";
    }

    function finishWith(result) {
        if (finished)
            return;
        finished = true;
        pendingResult = result;
        verifyTimeout.stop();
        retryTimer.stop();
        if (verifyProc.running)
            verifyProc.running = false;
        exitAnim.start();
    }

    function startVerify() {
        if (finished)
            return;
        matchedInCurrentRun = false;
        uiState = "scanning";
        statusText = "请轻触指纹传感器以解锁密钥";
        verifyTimeout.restart();
        verifyProc.running = true;
    }

    Process {
        id: verifyProc
        command: ["fprintd-verify"]

        stdout: SplitParser {
            onRead: data => {
                if (data.indexOf("verify-match") !== -1) {
                    root.matchedInCurrentRun = true;
                }
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (root.finished)
                return;
            verifyTimeout.stop();

            if (exitCode === 0 && root.matchedInCurrentRun) {
                root.uiState = "success";
                root.statusText = "指纹验证通过";
                successDrawAnim.start();
                successDelayTimer.start();
                return;
            }

            if (root.attempt < root.maxAttempts) {
                root.attempt += 1;
                root.uiState = "error";
                root.statusText = "指纹不匹配，请再试一次";
                shakeAnim.restart();
                retryTimer.restart();
            } else {
                root.uiState = "error";
                root.statusText = "验证未通过，正在切换为密码输入...";
                shakeAnim.restart();
                fallbackDelayTimer.start();
            }
        }
    }

    Timer {
        id: verifyTimeout
        interval: 18000
        repeat: false
        onTriggered: {
            if (root.finished)
                return;
            if (verifyProc.running)
                verifyProc.running = false;
            root.uiState = "error";
            root.statusText = "等待超时，正在切换为密码输入...";
            shakeAnim.restart();
            fallbackDelayTimer.start();
        }
    }

    Timer {
        id: retryTimer
        interval: 680
        repeat: false
        onTriggered: root.startVerify()
    }

    Timer {
        id: successDelayTimer
        interval: 460
        repeat: false
        onTriggered: root.finishWith("MATCH")
    }

    Timer {
        id: fallbackDelayTimer
        interval: 520
        repeat: false
        onTriggered: root.finishWith("FALLBACK")
    }

    PanelWindow {
        id: win

        // 不设置 anchors 时，Wayland LayerShell 自动将窗口精准居中
        color: "transparent"
        implicitWidth: 380
        implicitHeight: 350
        exclusionMode: ExclusionMode.Ignore

        WlrLayershell.namespace: "gpg-fprint-prompt"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Item {
            id: container
            anchors.fill: parent
            focus: true

            Keys.onEscapePressed: root.finishWith("CANCEL")
            Keys.onReturnPressed: root.finishWith("FALLBACK")
            Keys.onEnterPressed: root.finishWith("FALLBACK")

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: 344
                height: 314
                radius: 20
                color: Qt.rgba(30 / 255, 30 / 255, 46 / 255, 0.90)
                border.width: 2
                border.color: root.uiState === "success"
                    ? Qt.rgba(166 / 255, 227 / 255, 161 / 255, 0.72)
                    : (root.uiState === "error"
                        ? Qt.rgba(243 / 255, 139 / 255, 168 / 255, 0.72)
                        : Qt.rgba(180 / 255, 190 / 255, 254 / 255, 0.36))

                scale: 0.90
                opacity: 0.0

                Behavior on border.color {
                    ColorAnimation { duration: 180 }
                }

                // 入场弹性缩放 + 淡入
                ParallelAnimation {
                    id: enterAnim
                    running: true
                    NumberAnimation {
                        target: card
                        property: "scale"
                        from: 0.90
                        to: 1.0
                        duration: 240
                        easing.type: Easing.OutBack
                        easing.overshoot: 1.15
                    }
                    NumberAnimation {
                        target: card
                        property: "opacity"
                        from: 0.0
                        to: 1.0
                        duration: 180
                        easing.type: Easing.OutCubic
                    }
                }

                // 退场缩放 + 淡出，结束后打印协议结果并退出
                ParallelAnimation {
                    id: exitAnim
                    NumberAnimation {
                        target: card
                        property: "scale"
                        to: 0.93
                        duration: 150
                        easing.type: Easing.InCubic
                    }
                    NumberAnimation {
                        target: card
                        property: "opacity"
                        to: 0.0
                        duration: 140
                        easing.type: Easing.InCubic
                    }
                    onFinished: {
                        console.log("__FPRINT_RESULT__=" + root.pendingResult);
                        Qt.quit();
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 24
                    spacing: 10

                    // 顶部 60fps 指纹动画区
                    Item {
                        id: iconStage
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 132
                        Layout.preferredHeight: 132

                        property real shakeOffset: 0
                        property real checkProgress: 0.0

                        onCheckProgressChanged: fpCanvas.requestPaint()

                        SequentialAnimation {
                            id: shakeAnim
                            NumberAnimation { target: iconStage; property: "shakeOffset"; to: -9; duration: 55; easing.type: Easing.OutQuad }
                            NumberAnimation { target: iconStage; property: "shakeOffset"; to: 9; duration: 70; easing.type: Easing.InOutQuad }
                            NumberAnimation { target: iconStage; property: "shakeOffset"; to: -6; duration: 65; easing.type: Easing.InOutQuad }
                            NumberAnimation { target: iconStage; property: "shakeOffset"; to: 5; duration: 60; easing.type: Easing.InOutQuad }
                            NumberAnimation { target: iconStage; property: "shakeOffset"; to: 0; duration: 55; easing.type: Easing.OutQuad }
                        }

                        NumberAnimation {
                            id: successDrawAnim
                            target: iconStage
                            property: "checkProgress"
                            from: 0.0
                            to: 1.0
                            duration: 340
                            easing.type: Easing.OutCubic
                        }

                        // 双层交替扩散呼吸波纹
                        Repeater {
                            model: 2
                            delegate: Rectangle {
                                id: ripple
                                required property int index
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: iconStage.shakeOffset
                                width: 76
                                height: width
                                radius: width / 2
                                color: "transparent"
                                border.width: 2
                                border.color: "#b4befe"
                                opacity: 0
                                visible: root.uiState === "scanning"

                                SequentialAnimation {
                                    running: root.uiState === "scanning" && !root.finished
                                    loops: Animation.Infinite

                                    PauseAnimation { duration: ripple.index * 750 }

                                    ParallelAnimation {
                                        NumberAnimation {
                                            target: ripple
                                            property: "width"
                                            from: 76
                                            to: 130
                                            duration: 1500
                                            easing.type: Easing.OutCubic
                                        }
                                        NumberAnimation {
                                            target: ripple
                                            property: "opacity"
                                            from: 0.50
                                            to: 0.0
                                            duration: 1500
                                            easing.type: Easing.OutQuad
                                        }
                                    }
                                }
                            }
                        }

                        // 中心圆形徽章
                        Rectangle {
                            id: badge
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: iconStage.shakeOffset
                            width: 78
                            height: 78
                            radius: 39
                            clip: true
                            color: root.uiState === "success"
                                ? Qt.rgba(166 / 255, 227 / 255, 161 / 255, 0.16)
                                : (root.uiState === "error"
                                    ? Qt.rgba(243 / 255, 139 / 255, 168 / 255, 0.16)
                                    : Qt.rgba(49 / 255, 50 / 255, 68 / 255, 0.96))
                            border.width: 2
                            border.color: root.uiState === "success"
                                ? "#a6e3a1"
                                : (root.uiState === "error" ? "#f38ba8" : "#b4befe")

                            Behavior on color { ColorAnimation { duration: 180 } }
                            Behavior on border.color { ColorAnimation { duration: 180 } }

                            // 矢量指纹 & 成功对勾画布
                            Canvas {
                                id: fpCanvas
                                anchors.fill: parent

                                Connections {
                                    target: root
                                    function onUiStateChanged() {
                                        fpCanvas.requestPaint();
                                    }
                                }

                                onPaint: {
                                    var ctx = getContext("2d");
                                    ctx.clearRect(0, 0, width, height);

                                    var cx = width / 2.0;
                                    var cy = height / 2.0;

                                    if (root.uiState === "success") {
                                        var p = iconStage.checkProgress;
                                        ctx.strokeStyle = "#a6e3a1";
                                        ctx.lineWidth = 4.2;
                                        ctx.lineCap = "round";
                                        ctx.lineJoin = "round";

                                        var x1 = cx - 15, y1 = cy + 1;
                                        var x2 = cx - 4,  y2 = cy + 12;
                                        var x3 = cx + 16, y3 = cy - 11;

                                        if (p > 0) {
                                            ctx.beginPath();
                                            ctx.moveTo(x1, y1);
                                            var s1 = Math.min(p / 0.42, 1.0);
                                            ctx.lineTo(x1 + (x2 - x1) * s1, y1 + (y2 - y1) * s1);
                                            if (p > 0.42) {
                                                var s2 = (p - 0.42) / 0.58;
                                                ctx.lineTo(x2 + (x3 - x2) * s2, y2 + (y3 - y2) * s2);
                                            }
                                            ctx.stroke();
                                        }
                                        return;
                                    }

                                    // 绘制对称矢量指纹纹路
                                    ctx.strokeStyle = root.uiState === "error" ? "#f38ba8" : "#b4befe";
                                    ctx.lineWidth = 2.4;
                                    ctx.lineCap = "round";

                                    var arcs = [
                                        [2.8,  -2.20,  1.10],
                                        [7.6,  -2.55,  0.85],
                                        [7.6,   1.45,  2.75],
                                        [13.4, -2.85,  0.45],
                                        [13.4,  1.05,  2.95],
                                        [19.2, -2.65, -0.15],
                                        [19.2,  0.55,  2.45],
                                        [25.0, -2.35, -0.55],
                                        [25.0,  0.15,  1.85],
                                        [25.0,  2.35,  3.35]
                                    ];

                                    for (var i = 0; i < arcs.length; i++) {
                                        ctx.beginPath();
                                        ctx.arc(cx, cy + 1.5, arcs[i][0], arcs[i][1], arcs[i][2], false);
                                        ctx.stroke();
                                    }
                                }
                            }

                            // 上下柔和扫描光束（GPU 硬件加速）
                            Rectangle {
                                id: scanBeam
                                visible: root.uiState === "scanning"
                                width: parent.width - 14
                                height: 22
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 8
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: Qt.rgba(180 / 255, 190 / 255, 254 / 255, 0.0) }
                                    GradientStop { position: 0.5; color: Qt.rgba(180 / 255, 190 / 255, 254 / 255, 0.42) }
                                    GradientStop { position: 1.0; color: Qt.rgba(180 / 255, 190 / 255, 254 / 255, 0.0) }
                                }

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: parent.width - 4
                                    height: 1.6
                                    radius: 1
                                    color: Qt.rgba(235 / 255, 240 / 255, 255 / 255, 0.85)
                                }

                                SequentialAnimation on y {
                                    running: root.uiState === "scanning" && !root.finished
                                    loops: Animation.Infinite
                                    NumberAnimation { from: 6; to: 50; duration: 1150; easing.type: Easing.InOutSine }
                                    NumberAnimation { from: 50; to: 6; duration: 1150; easing.type: Easing.InOutSine }
                                }
                            }
                        }
                    }

                    // 标题
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "GPG 指纹验证"
                        color: "#cdd6f4"
                        font.pixelSize: 18
                        font.bold: true
                    }

                    // 密钥信息副标题
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.maximumWidth: 292
                        text: root.descText
                        color: "#a6adc8"
                        font.pixelSize: 13
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                    }

                    // 动态状态提示
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 2
                        Layout.bottomMargin: 6
                        text: root.statusText
                        color: root.uiState === "success"
                            ? "#a6e3a1"
                            : (root.uiState === "error" ? "#f38ba8" : "#b4befe")
                        font.pixelSize: 13
                        font.weight: Font.DemiBold

                        Behavior on color { ColorAnimation { duration: 160 } }
                    }

                    // 底部操作按钮
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 12

                        // 取消按钮
                        Rectangle {
                            id: cancelBtn
                            implicitWidth: 118
                            implicitHeight: 36
                            radius: 10
                            color: cancelArea.containsMouse
                                ? Qt.rgba(69 / 255, 71 / 255, 90 / 255, 0.95)
                                : Qt.rgba(49 / 255, 50 / 255, 68 / 255, 0.92)
                            border.width: 1
                            border.color: cancelArea.containsMouse
                                ? Qt.rgba(180 / 255, 190 / 255, 254 / 255, 0.55)
                                : Qt.rgba(88 / 255, 91 / 255, 112 / 255, 0.65)

                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on border.color { ColorAnimation { duration: 120 } }

                            Text {
                                anchors.centerIn: parent
                                text: "取消"
                                color: "#cdd6f4"
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: cancelArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.finishWith("CANCEL")
                            }
                        }

                        // 改用密码按钮
                        Rectangle {
                            id: pwdBtn
                            implicitWidth: 118
                            implicitHeight: 36
                            radius: 10
                            color: pwdArea.containsMouse
                                ? Qt.rgba(180 / 255, 190 / 255, 254 / 255, 0.28)
                                : Qt.rgba(180 / 255, 190 / 255, 254 / 255, 0.16)
                            border.width: 1
                            border.color: pwdArea.containsMouse
                                ? "#b4befe"
                                : Qt.rgba(180 / 255, 190 / 255, 254 / 255, 0.45)

                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on border.color { ColorAnimation { duration: 120 } }

                            Text {
                                anchors.centerIn: parent
                                text: "改用密码"
                                color: "#b4befe"
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: pwdArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.finishWith("FALLBACK")
                            }
                        }
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        startVerify();
    }
}
