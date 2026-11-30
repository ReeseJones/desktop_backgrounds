/*
    SPDX-FileCopyrightText: 2026 Reese Jones <reesedrjones@gmail.com>
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.taskmanager as TaskManager

WallpaperItem {
    id: root

    property bool manuallyPaused: false
    readonly property bool hasObscuringWindow: windowMonitorLoader.item ? windowMonitorLoader.item.obscured : false

    readonly property int currentPreset: Number(root.configuration.Preset ?? -1)
    readonly property int currentRenderMode: Number(root.configuration.RenderMode ?? 1)
    readonly property bool isLiveRenderMode: currentRenderMode !== 0

    readonly property rect monitorScreenGeometry: {
        const p = root.parent;
        if (p !== null && p !== undefined && p.screenGeometry !== undefined) {
            const pg = p.screenGeometry;
            if (pg && pg.width > 0 && pg.height > 0) {
                return Qt.rect(Math.round(pg.x), Math.round(pg.y), Math.round(pg.width), Math.round(pg.height));
            }
        }
        const win = root.Window.window;
        if (win !== null && win !== undefined && win.screenGeometry !== undefined) {
            const wg = win.screenGeometry;
            if (wg && wg.width > 0 && wg.height > 0) {
                return Qt.rect(Math.round(wg.x), Math.round(wg.y), Math.round(wg.width), Math.round(wg.height));
            }
        }
        if (root.Screen.width > 0 && root.Screen.height > 0) {
            return Qt.rect(Math.round(root.Screen.virtualX), Math.round(root.Screen.virtualY),
                           Math.round(root.Screen.width), Math.round(root.Screen.height));
        }
        return Qt.rect(0, 0, 0, 0);
    }

    function configColor(val, fallback) {
        if (val === undefined || val === null) {
            return fallback;
        }
        const s = String(val);
        return s.length > 0 ? val : fallback;
    }

    accentColor: configColor(root.configuration.ColorAccent, "#0ee8ff")

    contextualActions: [
        PlasmaCore.Action {
            text: qsTr("Next Cosmic Scene")
            icon.name: "view-refresh"
            onTriggered: {
                if (root.currentPreset < 0) {
                    shaderView.triggerNextCycleScene();
                } else {
                    root.configuration.Preset = (root.currentPreset + 1) % shaderView.shaderUrls.length;
                    root.configuration.writeConfig();
                }
            }
        },
        PlasmaCore.Action {
            text: root.isLiveRenderMode
                  ? (root.manuallyPaused ? qsTr("Resume Cosmic Animation") : qsTr("Pause Cosmic Animation"))
                  : (root.manuallyPaused ? qsTr("Resume Cosmic Cycling") : qsTr("Pause Cosmic Cycling"))
            icon.name: root.manuallyPaused ? "media-playback-start" : "media-playback-pause"
            onTriggered: {
                root.manuallyPaused = !root.manuallyPaused;
            }
        }
    ]

    Loader {
        id: windowMonitorLoader
        active: Boolean(root.configuration.PauseWhenMaximized ?? true) && root.isLiveRenderMode

        sourceComponent: Component {
            Item {
                id: monitorItem
                property bool obscured: false

                TaskManager.ActivityInfo {
                    id: activityInfo
                }

                TaskManager.TasksModel {
                    id: tasksModel
                    filterByCurrentVirtualDesktop: true
                    filterByActivity: true
                    filterByScreen: false
                    filterHidden: true
                    filterMinimized: true
                    groupMode: TaskManager.TasksModel.GroupDisabled

                    activity: activityInfo.currentActivity
                    screenGeometry: root.monitorScreenGeometry

                    function updateObscuringState() {
                        const mg = tasksModel.screenGeometry;
                        if (mg.width <= 0 || mg.height <= 0) {
                            monitorItem.obscured = false;
                            return;
                        }
                        let found = false;
                        const total = rowCount();
                        for (let i = 0; i < total; ++i) {
                            const idx = index(i, 0);
                            const isWindow = Boolean(data(idx, TaskManager.AbstractTasksModel.IsWindow));
                            if (!isWindow) {
                                continue;
                            }
                            const isMax = Boolean(data(idx, TaskManager.AbstractTasksModel.IsMaximized));
                            const isFull = Boolean(data(idx, TaskManager.AbstractTasksModel.IsFullScreen));
                            if (!isMax && !isFull) {
                                continue;
                            }
                            let winRect = data(idx, TaskManager.AbstractTasksModel.ScreenGeometry);
                            if (!winRect || winRect.width <= 0 || winRect.height <= 0) {
                                winRect = data(idx, TaskManager.AbstractTasksModel.Geometry);
                            }
                            if (!winRect || winRect.width <= 0 || winRect.height <= 0) {
                                continue;
                            }
                            const cx = winRect.x + winRect.width * 0.5;
                            const cy = winRect.y + winRect.height * 0.5;
                            if (cx >= mg.x && cx < mg.x + mg.width && cy >= mg.y && cy < mg.y + mg.height) {
                                found = true;
                                break;
                            }
                        }
                        monitorItem.obscured = found;
                    }

                    onRowsInserted: updateObscuringState()
                    onRowsRemoved: updateObscuringState()
                    onDataChanged: updateObscuringState()
                    onModelReset: updateObscuringState()
                    onScreenGeometryChanged: updateObscuringState()
                    onActivityChanged: updateObscuringState()
                    Component.onCompleted: updateObscuringState()
                }
            }
        }
    }

    CosmicShaderView {
        id: shaderView
        anchors.fill: parent
        renderMode: root.currentRenderMode
        cloudScale: Number(root.configuration.CloudScalePercent ?? 33) / 100.0
        preset: root.currentPreset
        speed: Number(root.configuration.SpeedPercent ?? 75) / 100.0
        starDensity: Number(root.configuration.StarDensityPercent ?? 100) / 100.0
        brightness: Number(root.configuration.BrightnessPercent ?? 100) / 100.0
        colorBalance: Number(root.configuration.ColorBalance ?? 0) / 100.0
        offsetX: Number(root.configuration.OffsetXPercent ?? 0) / 100.0
        offsetY: Number(root.configuration.OffsetYPercent ?? 0) / 100.0
        colorBg: root.configColor(root.configuration.ColorBackground, "#06091c")
        colorPrimary: root.configColor(root.configuration.ColorPrimary, "#1038b8")
        colorSecondary: root.configColor(root.configuration.ColorSecondary, "#8c24e0")
        colorAccent: root.configColor(root.configuration.ColorAccent, "#0ee8ff")
        rotateColors: Boolean(root.configuration.RotateColors ?? false)
        cycleHoldSeconds: Number(root.configuration.CycleHoldSeconds ?? 360)
        cycleBlendSeconds: Number(root.configuration.CycleBlendSeconds ?? 3)
        fpsLimit: Number(root.configuration.FpsLimit ?? 30)
        paused: root.manuallyPaused
                || (root.isLiveRenderMode && root.hasObscuringWindow)
                || (root.Window.window !== null && !root.Window.window.visible)
    }
}
