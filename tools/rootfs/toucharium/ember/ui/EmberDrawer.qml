// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick 2.15
import QtQuick.Controls 2.5

FocusScope {
    id: root
    property var apps: []
    property int category: 0
    property bool clockPage: false
    property date now: new Date()
    property alias searchField: query
    readonly property bool moving: body.moving
    readonly property var groups: ["Todos os apps", "Mídia", "Criar", "Jogos", "Sistema"]
    readonly property var colors: ["#c8b8ff", "#ff6a2b", "#dfff5e", "#7fd4ff", "#f3f0e8"]
    readonly property real scale: Math.max(0.8, Math.min(1.8, width / 390))
    readonly property var visibleApps: filteredApps()
    signal applicationSelected(string appId)

    function groupFor(app) {
        var text = (app.appId + " " + app.name).toLowerCase();
        if (/music|música|media|video|gallery|galeria|photo|camera|podcast/.test(text)) return 1;
        if (/terminal|editor|write|notes|document|calc|arquiv|filemanager/.test(text)) return 2;
        if (/game|jogo|chess|solitaire|sudoku/.test(text)) return 3;
        return 4;
    }
    function iconFor(app) {
        var id = (app.appId + " " + app.name).toLowerCase();
        var names = [["browser|navegador|morph", "browser"], ["filemanager|arquivos", "folder"],
                     ["terminal", "terminal"], ["settings|configura", "settings"],
                     ["calc", "calculator"], ["clock|relógio", "clock"],
                     ["music|música", "music"], ["gallery|galeria", "gallery"]];
        for (var i = 0; i < names.length; ++i)
            if (new RegExp(names[i][0]).test(id))
                return Qt.resolvedUrl("icons/" + names[i][1] + ".svg");
        return app.icon;
    }
    function filteredApps() {
        var text = query.text.toLocaleLowerCase().trim();
        return apps.filter(function(app) {
            return (text.length > 0 || category === 0 || groupFor(app) === category)
                    && app.name.toLocaleLowerCase().indexOf(text) !== -1;
        });
    }
    function reset() { query.text = ""; clockPage = false; category = 0 }
    function launch(index) {
        if (index >= 0 && index < visibleApps.length)
            applicationSelected(visibleApps[index].appId);
    }
    FontLoader { id: typeface; source: "BricolageGrotesque.ttf" }
    Timer { interval: 1000; running: root.visible; repeat: true; onTriggered: root.now = new Date() }
    Rectangle { anchors.fill: parent; color: "#141414" }
    Column {
        id: header
        x: 16 * root.scale
        width: parent.width - 32 * root.scale
        spacing: 12 * root.scale
        topPadding: 20 * root.scale
        Text {
            width: parent.width
            text: root.clockPage ? "Ember" : Qt.formatDate(root.now, "ddd d")
            color: "#f3f0e8"
            font { family: typeface.name; pixelSize: 40 * root.scale; bold: true }
            MouseArea { anchors.fill: parent; onClicked: root.clockPage = !root.clockPage }
            Accessible.name: qsTr("Alternar relógio e aplicativos")
        }
        TextField {
            id: query
            objectName: "emberSearch"
            width: parent.width
            height: 50 * root.scale
            visible: !root.clockPage
            placeholderText: qsTr("Pesquisar aplicativos")
            color: "#141414"
            font { family: typeface.name; pixelSize: 16 * root.scale }
            leftPadding: 18 * root.scale
            selectByMouse: true
            background: Rectangle { radius: 22 * root.scale; color: "#f3f0e8" }
            onTextChanged: body.contentY = 0
            onAccepted: root.launch(0)
            Accessible.name: placeholderText
        }
        Button {
            visible: root.clockPage
            width: parent.width
            text: qsTr("Abrir aplicativos")
            onClicked: root.clockPage = false
        }
    }
    Column {
        visible: root.clockPage
        anchors { top: header.bottom; topMargin: 16; left: parent.left; right: parent.right; bottom: parent.bottom }
        Repeater {
            model: [Qt.formatTime(root.now, "hh"), Qt.formatTime(root.now, "mm")]
            Rectangle {
                width: parent.width
                height: Math.min(root.height * 0.27, 200 * root.scale)
                color: index === 0 ? "#ff6a2b" : "#c8b8ff"
                Text {
                    anchors.centerIn: parent
                    text: modelData
                    color: "#141414"
                    font { family: typeface.name; pixelSize: parent.height * 0.88; bold: true }
                }
                MouseArea { anchors.fill: parent; onClicked: root.clockPage = false }
            }
        }
        Rectangle {
            width: parent.width
            height: 90 * root.scale
            color: "#dfff5e"
            Text {
                anchors.centerIn: parent
                text: Qt.formatDate(root.now, "dddd, d MMM")
                font { family: typeface.name; pixelSize: 20 * root.scale; bold: true }
                color: "#141414"
            }
            MouseArea { anchors.fill: parent; onClicked: root.clockPage = false }
        }
    }
    Flickable {
        id: body
        objectName: "emberDrawers"
        visible: !root.clockPage
        anchors { top: header.bottom; topMargin: 18 * root.scale; bottom: parent.bottom; left: parent.left; right: parent.right }
        clip: true
        contentWidth: width
        contentHeight: drawers.height
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: drawers
            width: body.width
            Repeater {
                model: root.groups
                delegate: Rectangle {
                    id: slab
                    property bool expanded: query.text.length > 0 ? index === 0 : index === root.category
                    width: drawers.width
                    height: 62 * root.scale + (expanded ? grid.height + 20 * root.scale : 0)
                    color: root.colors[index]
                    radius: 22 * root.scale
                    clip: true
                    Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 22 * root.scale
                        color: parent.color
                    }
                    Button {
                        objectName: "emberGroup" + index
                        width: parent.width
                        height: 62 * root.scale
                        text: modelData
                        background: Item {}
                        contentItem: Text {
                            text: parent.text
                            leftPadding: 22 * root.scale
                            verticalAlignment: Text.AlignVCenter
                            color: "#141414"
                            font { family: typeface.name; pixelSize: 23 * root.scale; bold: true }
                        }
                        onClicked: {
                            query.text = "";
                            query.focus = false;
                            Qt.inputMethod.hide();
                            root.category = index;
                        }
                        Accessible.name: modelData
                    }
                    Grid {
                        id: grid
                        visible: slab.expanded
                        x: 14 * root.scale
                        y: 62 * root.scale
                        width: parent.width - 28 * root.scale
                        columns: root.width >= 600 ? 4 : 3
                        spacing: 8 * root.scale
                        Repeater {
                            model: slab.expanded ? root.visibleApps : []
                            delegate: Button {
                                objectName: "emberApp_" + modelData.appId
                                width: (grid.width - (grid.columns - 1) * grid.spacing) / grid.columns
                                height: 112 * root.scale
                                background: Rectangle {
                                    radius: 20 * root.scale
                                    color: parent.down ? "#26141414" : "transparent"
                                    border { color: "#141414"; width: 1.5 * root.scale }
                                }
                                contentItem: Item {
                                    Image {
                                        x: 10 * root.scale; y: 6 * root.scale
                                        width: 38 * root.scale; height: width
                                        source: root.iconFor(modelData)
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                    }
                                    Text {
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 * root.scale }
                                        text: modelData.name
                                        color: "#141414"
                                        font { family: typeface.name; pixelSize: 14 * root.scale; bold: true }
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }
                                onClicked: root.applicationSelected(modelData.appId)
                                Accessible.name: modelData.name
                            }
                        }
                        Text {
                            visible: root.visibleApps.length === 0
                            width: grid.width
                            text: qsTr("Nenhum aplicativo")
                            color: "#141414"
                            font { family: typeface.name; pixelSize: 16 * root.scale }
                        }
                    }
                }
            }
        }
    }
}
