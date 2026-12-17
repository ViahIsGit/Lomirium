/*
 * Copyright (C) 2016 Canonical Ltd.
 * Copyright (C) 2020-2021 UBports Foundation
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; version 3.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

// SPDX-License-Identifier: GPL-3.0-or-later
// Lomirium Ember adapter for the installed Lomiri application model.
import QtQuick 2.15
import Lomiri.Components 1.3
import QtQml.Models 2.15
import Lomiri.Launcher 0.1
import Utils 0.1
import "Ember"

FocusScope {
    id: root
    property int panelWidth: 0
    property url background
    property bool allowSlidingAnimation: false
    property bool draggingHorizontally: false
    property int dragDistance: 0
    readonly property bool fullyOpen: x === 0
    readonly property bool fullyClosed: x === -width
    readonly property bool moving: ember.moving
    readonly property Item searchTextField: ember.searchField
    readonly property real delegateWidth: units.gu(10)
    visible: x > -width
    signal applicationSelected(string appId)
    signal openRequested()
    signal hideRequested()

    Behavior on anchors.rightMargin {
        enabled: root.allowSlidingAnimation && !root.draggingHorizontally
        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
    }
    function focusInput() { ember.searchField.forceActiveFocus(); ember.searchField.selectAll() }
    function unFocusInput() { ember.searchField.focus = false; Qt.inputMethod.hide() }
    onFullyClosedChanged: if (fullyClosed) { ember.reset(); unFocusInput() }
    Keys.onEscapePressed: hideRequested()
    Keys.onPressed: {
        if (event.text.trim().length > 0) {
            focusInput();
            ember.searchField.text = event.text;
            event.accepted = true;
        }
    }

    AppDrawerModel { id: apps }
    AppDrawerProxyModel {
        id: sorted
        source: apps
        filterString: ""
        sortBy: AppDrawerProxyModel.SortByAToZ
    }
    Connections {
        target: i18n
        function onLanguageChanged() { apps.refresh() }
    }
    function collectApps() {
        var result = [];
        for (var i = 0; i < catalog.count; ++i) {
            var app = catalog.objectAt(i);
            if (app) result.push({appId: app.appId, name: app.title, icon: app.icon});
        }
        ember.apps = result;
    }
    Instantiator {
        id: catalog
        model: sorted
        delegate: QtObject {
            property string appId: model.appId
            property string title: model.name
            property url icon: model.icon
            onTitleChanged: Qt.callLater(root.collectApps)
            onIconChanged: Qt.callLater(root.collectApps)
        }
        onObjectAdded: Qt.callLater(root.collectApps)
        onObjectRemoved: Qt.callLater(root.collectApps)
    }
    EmberDrawer {
        id: ember
        anchors { fill: parent; leftMargin: root.panelWidth; rightMargin: units.gu(2) }
        onApplicationSelected: root.applicationSelected(appId)
    }
    MouseArea {
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: units.gu(2)
        property real start: 0
        property real margin: 0
        onPressed: { start = mouse.x; margin = root.anchors.rightMargin }
        onPositionChanged: {
            if (!pressed) return;
            root.draggingHorizontally = true;
            root.anchors.rightMargin = Math.max(-root.width, margin + start - mouse.x);
        }
        onReleased: {
            root.draggingHorizontally = false;
            if (root.x < -root.width / 4) root.hideRequested();
            else root.openRequested();
        }
        onCanceled: { root.draggingHorizontally = false; root.openRequested() }
    }
}
