// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick 2.15
import QtTest 1.2
import QtQuick.Window 2.15
import "../../../../tools/rootfs/toucharium/ember/ui"

TestCase {
    name: "EmberDrawer"
    visible: true
    when: windowShown
    width: 390
    height: 790
    EmberDrawer { id: drawer; width: 390; height: 790 }
    SignalSpy { id: launched; target: drawer; signalName: "applicationSelected" }
    function initTestCase() {
        Window.window.width = 390;
        Window.window.height = 790;
        wait(100);
    }
    function init() {
        drawer.reset();
        drawer.apps = [
            {appId: "terminal.desktop", name: "Terminal", icon: ""},
            {appId: "music.desktop", name: "Música", icon: ""},
            {appId: "settings.desktop", name: "Configurações", icon: ""}
        ];
        launched.clear();
    }
    function test_searchLaunch() {
        drawer.searchField.text = "terminal";
        compare(drawer.visibleApps.length, 1);
        drawer.launch(0);
        compare(launched.count, 1);
        compare(launched.signalArguments[0][0], "terminal.desktop");
    }
    function test_categories() {
        drawer.category = 1;
        compare(drawer.visibleApps.length, 1);
        compare(drawer.visibleApps[0].appId, "music.desktop");
        drawer.searchField.text = "config";
        compare(drawer.visibleApps.length, 1);
        compare(drawer.visibleApps[0].appId, "settings.desktop");
    }
    function test_cardClick() {
        waitForRendering(drawer);
        wait(300);
        var card = findChild(drawer, "emberApp_terminal.desktop");
        verify(card !== null);
        verify(card.visible);
        mouseClick(card, card.width / 2, card.height / 2);
        compare(launched.count, 1);
        compare(launched.signalArguments[0][0], "terminal.desktop");
    }
    function test_emptyModelAndUpdates() {
        drawer.apps = [];
        compare(drawer.visibleApps.length, 0);
        drawer.launch(0);
        compare(launched.count, 0);
        drawer.apps = [{appId: "new.desktop", name: "Novo", icon: ""}];
        compare(drawer.visibleApps.length, 1);
    }
    function test_reset() {
        drawer.clockPage = true;
        drawer.searchField.text = "x";
        drawer.reset();
        compare(drawer.clockPage, false);
        compare(drawer.searchField.text, "");
        compare(drawer.visibleApps.length, 3);
    }
}
