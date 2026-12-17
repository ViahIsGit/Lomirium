// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick 2.15
import QtQuick.Window 2.15
import Lomiri.Components 1.3
import "file:///usr/share/lomiri/Launcher" as ShellLauncher

Window {
    width: 440
    height: 850
    visible: true
    property string selected: ""
    property int attempts: 0
    ShellLauncher.Drawer {
        id: drawer
        anchors.fill: parent
        onApplicationSelected: selected = appId
    }
    Timer {
        interval: 250
        running: true
        repeat: true
        onTriggered: {
            var ember = drawer.searchTextField.parent.parent;
            if (ember.apps.length > 0) {
                var first = ember.apps[0];
                drawer.searchTextField.text = first.name;
                if (ember.visibleApps.length === 0) {
                    console.error("EMBER_NATIVE_SEARCH_FAILED");
                    Qt.exit(1);
                    return;
                }
                var expected = ember.visibleApps[0].appId;
                ember.launch(0);
                if (selected !== expected) {
                    console.error("EMBER_NATIVE_ACTIVATION_FAILED");
                    Qt.exit(1);
                    return;
                }
                console.log("EMBER_NATIVE_OK", ember.apps.length);
                Qt.quit();
            } else if (++attempts >= 40) {
                console.error("EMBER_NATIVE_EMPTY_CATALOG");
                Qt.exit(1);
            }
        }
    }
}
