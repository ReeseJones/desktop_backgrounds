/*
    SPDX-FileCopyrightText: 2026 Reese Jones <reesedrjones@gmail.com>
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

Item {
    id: root

    property int renderMode: 1 // 0: Static, 1: Live
    property real cloudScale: 0.33 // 0.25, 0.33, 0.50, 1.00 (Live mode only)
    property int preset: -1
    property real speed: 0.75
    property real starDensity: 1.0
    property real brightness: 1.0
    property real colorBalance: 0.0
    property real offsetX: 0.0
    property real offsetY: 0.0
    property color colorBg: "#06091c"
    property color colorPrimary: "#1038b8"
    property color colorSecondary: "#8c24e0"
    property color colorAccent: "#0ee8ff"
    property int fpsLimit: 30
    property bool paused: false
    property real initialTime: 0.0
    property real elapsedTime: initialTime
    property real cycleHoldSeconds: 360.0
    property real cycleBlendSeconds: 3.0
    property real initialCycleTime: 0.0
    property real cycleClock: initialCycleTime
    property bool rotateColors: false
    property real colorCyclePeriodSeconds: 0.0
    property real initialColorTime: 0.0
    property real colorClock: initialColorTime

    readonly property var shaderUrls: [
        Qt.resolvedUrl("../shaders/cosmic_nebula.frag.qsb"),
        Qt.resolvedUrl("../shaders/event_horizon.frag.qsb"),
        Qt.resolvedUrl("../shaders/deep_aurora.frag.qsb")
    ]
    readonly property url noiseLutShaderUrl: Qt.resolvedUrl("../shaders/noise_lut.frag.qsb")
    readonly property url starsBakeShaderUrl: Qt.resolvedUrl("../shaders/stars_bake.frag.qsb")
    readonly property url compositeShaderUrl: Qt.resolvedUrl("../shaders/composite.frag.qsb")
    readonly property url eventHorizonRingShaderUrl: Qt.resolvedUrl("../shaders/event_horizon_ring.frag.qsb")
    readonly property url cloudBlitShaderUrl: Qt.resolvedUrl("../shaders/cloud_blit.frag.qsb")
    readonly property int sceneCount: shaderUrls.length

    readonly property bool isStaticMode: renderMode === 0
    readonly property bool isLiveMode: renderMode !== 0
    readonly property bool windowVisible: root.Window.window !== null ? root.Window.window.visible : true

    readonly property real dpr: (Screen.devicePixelRatio > 0) ? Screen.devicePixelRatio : 1.0
    readonly property int physWidth: Math.max(1, Math.round(Math.max(1.0, width) * dpr))
    readonly property int physHeight: Math.max(1, Math.round(Math.max(1.0, height) * dpr))
    readonly property real clampedCloudScale: Math.max(0.25, Math.min(1.0, cloudScale))
    readonly property int liveCloudHeight: (physHeight <= 1 || physWidth <= 1)
                                         ? 1
                                         : Math.min(physHeight, Math.max(Math.min(physHeight, 270), Math.round(physHeight * clampedCloudScale)))
    readonly property int liveCloudWidth: (physHeight <= 1 || physWidth <= 1)
                                        ? 1
                                        : Math.max(1, Math.round(physWidth * (liveCloudHeight / physHeight)))

    readonly property bool autoCycle: preset < 0
    readonly property real slotHold: Math.max(1.0, cycleHoldSeconds)
    readonly property real slotBlend: Math.max(0.0, cycleBlendSeconds)
    readonly property real slotDuration: slotHold + slotBlend
    // One major hue step (60 deg, 1/6 turn) per ~1.131x full background cycle (irrational
    // Math.SQRT2 * 0.8 desync factor) so (scene, color) pairings never repeat identically.
    readonly property real colorDesyncFactor: Math.SQRT2 * 0.8
    readonly property real fullSceneCycleSeconds: slotDuration * sceneCount
    readonly property real defaultColorCyclePeriodSeconds: fullSceneCycleSeconds * 6.0 * colorDesyncFactor
    readonly property real effectiveColorCyclePeriod: colorCyclePeriodSeconds > 0.001
                                                      ? colorCyclePeriodSeconds
                                                      : defaultColorCyclePeriodSeconds
    // Static mode advances ~53.03 deg (1 / (6 * sqrt(2) * 0.8) turns) per Hold Duration
    readonly property real staticColorStepTurns: 1.0 / (6.0 * colorDesyncFactor)
    readonly property real clampedColorClock: Math.max(0.0, colorClock)
    readonly property real colorHueShiftTurns: (isLiveMode && rotateColors && effectiveColorCyclePeriod > 0.001)
                                               ? ((clampedColorClock / effectiveColorCyclePeriod) % 1.0)
                                               : 0.0

    readonly property color effectiveColorBg: root.shiftColorHue(root.colorBg, root.colorHueShiftTurns)
    readonly property color effectiveColorPrimary: root.shiftColorHue(root.colorPrimary, root.colorHueShiftTurns)
    readonly property color effectiveColorSecondary: root.shiftColorHue(root.colorSecondary, root.colorHueShiftTurns)
    readonly property color effectiveColorAccent: root.shiftColorHue(root.colorAccent, root.colorHueShiftTurns)
    readonly property color effectiveLinearPrimary: root.gammaBoostColor(root.effectiveColorPrimary)
    readonly property color effectiveLinearSecondary: root.gammaBoostColor(root.effectiveColorSecondary)
    readonly property color effectiveLinearAccent: root.gammaBoostColor(root.effectiveColorAccent)

    readonly property real clampedCycleClock: Math.max(0.0, cycleClock)
    readonly property int cycleSlot: Math.floor(clampedCycleClock / slotDuration)
    readonly property real inSlot: clampedCycleClock - cycleSlot * slotDuration
    readonly property int autoBaseIndex: cycleSlot % shaderUrls.length
    readonly property int autoNextIndex: (autoBaseIndex + 1) % shaderUrls.length
    readonly property real autoRawBlend: (slotBlend > 0.001 && inSlot >= slotHold)
                                         ? Math.min(1.0, Math.max(0.0, (inSlot - slotHold) / slotBlend))
                                         : 0.0
    readonly property real autoSmoothBlend: autoRawBlend * autoRawBlend * (3.0 - 2.0 * autoRawBlend)

    property int manualBaseIndex: 0
    property int manualNextIndex: 0
    property real manualBlend: 0.0
    property int manualLiveSlot: 0
    property bool _initialized: false
    property bool _wasAuto: preset < 0

    readonly property int activeBaseIndex: autoCycle ? autoBaseIndex : manualBaseIndex
    readonly property int activeNextIndex: autoCycle ? autoNextIndex : manualNextIndex
    readonly property real activeBlend: autoCycle ? autoSmoothBlend : manualBlend
    readonly property int activeLiveSlot: autoCycle ? (cycleSlot % 2) : manualLiveSlot
    readonly property int liveSlot0Scene: (activeLiveSlot === 0) ? activeBaseIndex : activeNextIndex
    readonly property int liveSlot1Scene: (activeLiveSlot === 1) ? activeBaseIndex : activeNextIndex
    readonly property bool isTransitioning: activeBlend > 0.0005
    readonly property int effectiveFpsLimit: {
        if (root.fpsLimit < 0) {
            if (root.isTransitioning) {
                return 30;
            }
            return (root.activeBaseIndex === 0) ? 15 : 20;
        }
        if (root.fpsLimit === 0) {
            return 60;
        }
        return Math.max(1, Math.min(60, root.fpsLimit));
    }
    readonly property real screenPhaseFraction: {
        const screens = Application.screens;
        const count = screens ? screens.length : 0;
        if (count <= 1) {
            return 0.0;
        }
        const myName = root.Screen.name;
        const myX = root.Screen.virtualX;
        const myY = root.Screen.virtualY;
        for (let i = 0; i < count; ++i) {
            const s = screens[i];
            if (s.name === myName && s.virtualX === myX && s.virtualY === myY) {
                return i / count;
            }
        }
        for (let j = 0; j < count; ++j) {
            if (screens[j].name === myName) {
                return j / count;
            }
        }
        return 0.0;
    }
    readonly property bool liveSlot0Active: isLiveMode && ((activeLiveSlot === 0) || isTransitioning)
    readonly property bool liveSlot1Active: isLiveMode && ((activeLiveSlot === 1) || isTransitioning)
    readonly property bool needsHighFps: isLiveMode && visible && windowVisible && !paused && (speed > 0.001 || isTransitioning)
    readonly property bool needsLowFpsCycleTick: isLiveMode && visible && windowVisible && !paused && (autoCycle || rotateColors) && !needsHighFps
    readonly property bool shouldRunStaticHoldTimer: isStaticMode && visible && windowVisible && !paused && (autoCycle || rotateColors)

    // Frame-synchronized 5-stage bake state machine:
    // 5 = Noise LUT, 4 = Starfield cache, 3 = Cloud pass, 2 = Static slot capture, 1 = Settle, 0 = Idle
    property int bakeStage: 0
    property int _nextBakeStage: 0
    property bool bakeActive: false
    property bool _initialBakeComplete: false
    property bool _bakeSlot0: false
    property bool _bakeSlot1: false
    property bool _bakeLiveClouds: false
    property bool _bakeStartFadeOnDone: false

    // Static Baked Mode (Mode A) ping-pong state
    property int activeStaticSlot: 0
    property int _pendingIncomingSlot: 1
    property int staticColorStep: 0
    property real staticBakedTime: initialTime
    property bool _staticTransitionPending: false
    property real staticFadeProgress: 0.0

    property bool _noiseLutBaked: false
    property bool _normalStarsDirty: true
    property bool _deflectStarsDirty: true

    property int slot0Scene: 0
    property int slot0ColorStep: 0
    property real slot0Time: 0.0
    property bool slot0Visible: false
    property real slot0Opacity: 1.0
    property int slot0Z: 1
    property bool slot0Allocated: false
    property bool slot0CloudAllocated: false

    property int slot1Scene: 0
    property int slot1ColorStep: 0
    property real slot1Time: 0.0
    property bool slot1Visible: false
    property real slot1Opacity: 0.0
    property int slot1Z: 0
    property bool slot1Allocated: false
    property bool slot1CloudAllocated: false

    readonly property bool needNormalStars: {
        if (isLiveMode) {
            return false;
        }
        return (slot0Allocated && slot0Scene !== 1) || (slot1Allocated && slot1Scene !== 1);
    }

    readonly property bool needDeflectStars: {
        if (isLiveMode) {
            return false;
        }
        return (slot0Allocated && slot0Scene === 1) || (slot1Allocated && slot1Scene === 1);
    }

    readonly property bool ehOnSlot0: root.liveSlot0Active && root.liveSlot0Scene === 1
    readonly property bool ehOnSlot1: root.liveSlot1Active && root.liveSlot1Scene === 1
    readonly property bool showLiveEhRing: root.isLiveMode && (ehOnSlot0 || ehOnSlot1)
    readonly property real liveEhOpacity: {
        if (!showLiveEhRing) {
            return 0.0;
        }
        if (ehOnSlot0 && ehOnSlot1) {
            return 1.0;
        }
        if (ehOnSlot0) {
            return (root.activeLiveSlot === 0)
                   ? (root.isTransitioning ? (1.0 - root.activeBlend) : 1.0)
                   : root.activeBlend;
        }
        return (root.activeLiveSlot === 1)
               ? (root.isTransitioning ? (1.0 - root.activeBlend) : 1.0)
               : root.activeBlend;
    }

    readonly property color activeStaticBgColor: root.colorForStaticStep(
        root.colorBg,
        root.activeStaticSlot === 0 ? root.slot0ColorStep : root.slot1ColorStep
    )

    function gammaBoostColor(c: color): color {
        const r = Math.pow(Math.max(0.0001, Math.min(1.0, c.r)), 1.25);
        const g = Math.pow(Math.max(0.0001, Math.min(1.0, c.g)), 1.25);
        const b = Math.pow(Math.max(0.0001, Math.min(1.0, c.b)), 1.25);
        return Qt.rgba(r, g, b, c.a);
    }

    function shiftColorHue(baseColor: color, hueTurns: real): color {
        if (Math.abs(hueTurns) < 0.00001 || baseColor.hslHue < 0.0 || baseColor.hslSaturation <= 0.0001) {
            return baseColor;
        }
        const shiftedHue = ((baseColor.hslHue + hueTurns) % 1.0 + 1.0) % 1.0;
        return Qt.hsla(shiftedHue, baseColor.hslSaturation, baseColor.hslLightness, baseColor.a);
    }

    function colorShiftForStaticStep(step: int): real {
        if (!root.rotateColors) {
            return 0.0;
        }
        return ((step * root.staticColorStepTurns) % 1.0 + 1.0) % 1.0;
    }

    function colorForStaticStep(baseColor: color, step: int): color {
        return root.shiftColorHue(baseColor, root.colorShiftForStaticStep(step));
    }

    function linearColorForStaticStep(baseColor: color, step: int): color {
        return root.gammaBoostColor(root.colorForStaticStep(baseColor, step));
    }

    function clampSceneIndex(idx: int): int {
        return Math.max(0, Math.min(shaderUrls.length - 1, idx));
    }

    function computeNeedNormalStars(): bool {
        if (root.renderMode !== 0) {
            return false;
        }
        return (root.slot0Allocated && root.slot0Scene !== 1)
               || (root.slot1Allocated && root.slot1Scene !== 1);
    }

    function computeNeedDeflectStars(): bool {
        if (root.renderMode !== 0) {
            return false;
        }
        return (root.slot0Allocated && root.slot0Scene === 1)
               || (root.slot1Allocated && root.slot1Scene === 1);
    }

    function checkShouldRunStaticHoldTimer(): bool {
        return root.renderMode === 0
               && root.visible
               && root.windowVisible
               && !root.paused
               && (root.preset < 0 || root.rotateColors);
    }

    function checkNeedsHighFps(): bool {
        const isAuto = root.preset < 0;
        const trans = (isAuto ? root.autoSmoothBlend : root.manualBlend) > 0.0005;
        return root.renderMode !== 0
               && root.visible
               && root.windowVisible
               && !root.paused
               && (root.speed > 0.001 || trans);
    }

    function needsStarBake(): bool {
        return (root.computeNeedNormalStars() && root._normalStarsDirty)
               || (root.computeNeedDeflectStars() && root._deflectStarsDirty);
    }

    function requestBake(bakeSlot0: bool, bakeSlot1: bool, bakeLive: bool, startFadeAfter: bool) {
        if (!root._initialized) {
            return;
        }
        if (bakeSlot0) {
            root._bakeSlot0 = true;
            root.slot0CloudAllocated = true;
        }
        if (bakeSlot1) {
            root._bakeSlot1 = true;
            root.slot1CloudAllocated = true;
        }
        if (bakeLive) {
            root._bakeLiveClouds = true;
        }
        if (startFadeAfter) {
            root._bakeStartFadeOnDone = true;
        }

        let startStage = 3;
        if (!root._noiseLutBaked) {
            startStage = 5;
        } else if (root.needsStarBake()) {
            startStage = 4;
        }
        root._nextBakeStage = Math.max(root._nextBakeStage, startStage);
        root.bakeActive = true;
    }

    function advanceBakeStage() {
        // Retire flags for the frame that just finished rendering
        if (root.bakeStage === 5) {
            root._noiseLutBaked = true;
        } else if (root.bakeStage === 4) {
            if (root.needNormalStars) {
                root._normalStarsDirty = false;
            }
            if (root.needDeflectStars) {
                root._deflectStarsDirty = false;
            }
        }

        // Skip stages whose prerequisites are already up-to-date
        let nextStage = root._nextBakeStage;
        if (nextStage === 5 && root._noiseLutBaked) {
            nextStage = 4;
        }
        if (nextStage === 4 && !root.needsStarBake()) {
            nextStage = 3;
        }
        if (nextStage === 3 && !root._bakeSlot0 && !root._bakeSlot1 && !root._bakeLiveClouds) {
            nextStage = 0;
        }
        if (nextStage === 2 && !root._bakeSlot0 && !root._bakeSlot1) {
            nextStage = 1;
        }

        root.bakeStage = nextStage;

        if (nextStage === 5) {
            noiseLutSource.scheduleUpdate();
            root._nextBakeStage = 4;
        } else if (nextStage === 4) {
            if (root.computeNeedNormalStars() && root._normalStarsDirty) {
                starBakeNormal.scheduleUpdate();
            }
            if (root.computeNeedDeflectStars() && root._deflectStarsDirty) {
                starBakeDeflected.scheduleUpdate();
            }
            root._nextBakeStage = 3;
        } else if (nextStage === 3) {
            const isStatic = root.renderMode === 0;
            if (!isStatic && root._bakeLiveClouds) {
                if (root.liveSlot0Active) {
                    liveSlot0CloudSource.scheduleUpdate();
                }
                if (root.liveSlot1Active) {
                    liveSlot1CloudSource.scheduleUpdate();
                }
            }
            if (isStatic) {
                if (root._bakeSlot0) {
                    slot0CloudSource.scheduleUpdate();
                }
                if (root._bakeSlot1) {
                    slot1CloudSource.scheduleUpdate();
                }
            }
            root._nextBakeStage = isStatic ? 2 : 1;
        } else if (nextStage === 2) {
            if (root.renderMode === 0) {
                if (root._bakeSlot0) {
                    staticSlot0.scheduleUpdate();
                }
                if (root._bakeSlot1) {
                    staticSlot1.scheduleUpdate();
                }
            }
            root._nextBakeStage = 1;
        } else if (nextStage === 1) {
            // Settle frame: staticSlot*.live is now false while cloud FBOs remain valid for 1 frame
            root._nextBakeStage = 0;
        } else {
            root._bakeSlot0 = false;
            root._bakeSlot1 = false;
            root._bakeLiveClouds = false;
            root.slot0CloudAllocated = false;
            root.slot1CloudAllocated = false;
            root.bakeActive = false;
            if (root.physWidth > 1 && root.physHeight > 1) {
                root._initialBakeComplete = true;
            }

            if (root._bakeStartFadeOnDone) {
                root._bakeStartFadeOnDone = false;
                if (root.renderMode === 0 && root._staticTransitionPending) {
                    if (root.slotBlend <= 0.001) {
                        root.completeStaticSwap();
                    } else {
                        const incoming = root._pendingIncomingSlot;
                        root.setSlotZ(incoming, 2);
                        root.setSlotOpacity(incoming, 0.0);
                        staticFadeAnim.duration = Math.max(50, Math.round(root.slotBlend * 1000));
                        staticFadeAnim.start();
                    }
                }
            }
        }
    }

    function performStarsAndActiveRebake() {
        root._normalStarsDirty = true;
        root._deflectStarsDirty = true;
        if (!root._initialized) {
            return;
        }
        if (root.renderMode !== 0) {
            root.scheduleLiveRebake();
        } else if (root.paused) {
            root.syncStaticDeterministicFromProps();
        } else {
            const cur = root.activeStaticSlot;
            const other = 1 - cur;
            const otherAllocated = (other === 0 ? root.slot0Allocated : root.slot1Allocated);
            root.requestBake(cur === 0 || otherAllocated, cur === 1 || otherAllocated, false, false);
        }
    }

    function scheduleStarRebake() {
        root._normalStarsDirty = true;
        root._deflectStarsDirty = true;
        if (!root._initialized) {
            return;
        }
        if (root.paused || !root._initialBakeComplete) {
            starRebakeDebounceTimer.stop();
            root.performStarsAndActiveRebake();
        } else {
            starRebakeDebounceTimer.restart();
        }
    }

    function scheduleResizeRebake() {
        root._normalStarsDirty = true;
        root._deflectStarsDirty = true;
        if (!root._initialized) {
            return;
        }
        if (root.paused || !root._initialBakeComplete) {
            resizeRebakeDebounceTimer.stop();
            root.performStarsAndActiveRebake();
        } else {
            resizeRebakeDebounceTimer.restart();
        }
    }

    function scheduleLiveRebake() {
        if (!root._initialized || root.renderMode === 0) {
            return;
        }
        root.requestBake(false, false, true, false);
    }

    function stepLiveFrame(dt: real) {
        root.advanceTime(dt);
        if (!root.bakeActive && root._noiseLutBaked && root.physWidth > 1 && root.physHeight > 1) {
            if (root.liveSlot0Active) {
                liveSlot0CloudSource.scheduleUpdate();
            }
            if (root.liveSlot1Active) {
                liveSlot1CloudSource.scheduleUpdate();
            }
        }
    }

    function scheduleNextLiveTick(nowMs: real) {
        if (!root._initialized || !root.needsHighFps) {
            fpsTimer.stop();
            return;
        }
        const periodMs = 1000.0 / Math.max(1, root.effectiveFpsLimit);
        const phaseMs = root.screenPhaseFraction * periodMs;
        const toleranceMs = periodMs * 0.25;
        const shifted = nowMs + toleranceMs - phaseMs;
        const nextIndex = Math.floor(shifted / periodMs) + 1;
        const targetMs = nextIndex * periodMs + phaseMs;
        fpsTimer.interval = Math.max(4, Math.ceil(targetMs - nowMs));
        fpsTimer.restart();
    }

    function scheduleInteractiveParamUpdate() {
        if (!root._initialized) {
            return;
        }
        if (root.renderMode !== 0) {
            if (root.paused || !root._initialBakeComplete) {
                liveParamDebounceTimer.stop();
                root.scheduleLiveRebake();
            } else if (!root.checkNeedsHighFps()) {
                liveParamDebounceTimer.restart();
            }
        } else if (root.paused || !root._initialBakeComplete) {
            staticRebakeDebounceTimer.stop();
            root.syncStaticDeterministicFromProps();
        } else {
            root.rebakeActiveStaticInPlace();
        }
    }

    function scheduleActivePipelineUpdate() {
        if (!root._initialized) {
            return;
        }
        if (root.renderMode !== 0) {
            root.scheduleLiveRebake();
        } else if (root.paused) {
            root.syncStaticDeterministicFromProps();
        } else {
            root.rebakeActiveStaticInPlace();
        }
    }

    function setSlotState(slotIdx: int, sceneIdx: int, stepVal: int, timeVal: real, vis: bool, opVal: real, zVal: int, alloc: bool) {
        if (slotIdx === 0) {
            root.slot0Scene = sceneIdx;
            root.slot0ColorStep = stepVal;
            root.slot0Time = timeVal;
            root.slot0Visible = vis;
            root.slot0Opacity = opVal;
            root.slot0Z = zVal;
            root.slot0Allocated = alloc;
        } else {
            root.slot1Scene = sceneIdx;
            root.slot1ColorStep = stepVal;
            root.slot1Time = timeVal;
            root.slot1Visible = vis;
            root.slot1Opacity = opVal;
            root.slot1Z = zVal;
            root.slot1Allocated = alloc;
        }
    }

    function setSlotOpacity(slotIdx: int, opVal: real) {
        if (slotIdx === 0) {
            root.slot0Opacity = opVal;
        } else {
            root.slot1Opacity = opVal;
        }
    }

    function setSlotZ(slotIdx: int, zVal: int) {
        if (slotIdx === 0) {
            root.slot0Z = zVal;
        } else {
            root.slot1Z = zVal;
        }
    }

    function getSlotScene(slotIdx: int): int {
        return slotIdx === 0 ? root.slot0Scene : root.slot1Scene;
    }

    function cancelStaticTimersAndAnims() {
        staticHoldTimer.stop();
        staticRebakeDebounceTimer.stop();
        if (staticFadeAnim.running) {
            staticFadeAnim.stop();
        }
        root._staticTransitionPending = false;
        root._bakeStartFadeOnDone = false;
    }

    function releaseStaticSlots() {
        root.cancelStaticTimersAndAnims();
        root._bakeSlot0 = false;
        root._bakeSlot1 = false;
        root.slot0CloudAllocated = false;
        root.slot1CloudAllocated = false;
        root.setSlotState(0, root.slot0Scene, root.slot0ColorStep, root.slot0Time, false, 0.0, 0, false);
        root.setSlotState(1, root.slot1Scene, root.slot1ColorStep, root.slot1Time, false, 0.0, 0, false);
    }

    function restartStaticHoldTimerIfNeeded() {
        if (root.checkShouldRunStaticHoldTimer() && !root._staticTransitionPending && !staticFadeAnim.running) {
            staticHoldTimer.interval = Math.max(1000, Math.round(root.slotHold * 1000));
            staticHoldTimer.restart();
        } else {
            staticHoldTimer.stop();
        }
    }

    function completeStaticSwap() {
        if (staticFadeAnim.running) {
            staticFadeAnim.stop();
        }
        const incoming = root._pendingIncomingSlot;
        const outgoing = 1 - incoming;
        root.activeStaticSlot = incoming;
        root.setSlotZ(incoming, 1);
        root.setSlotOpacity(incoming, 1.0);
        if (incoming === 0) {
            root.slot0Visible = true;
        } else {
            root.slot1Visible = true;
        }
        root.setSlotState(outgoing, root.getSlotScene(outgoing), 0, 0.0, false, 0.0, 0, false);
        if (outgoing === 0) {
            root.slot0CloudAllocated = false;
        } else {
            root.slot1CloudAllocated = false;
        }
        root._staticTransitionPending = false;
        root.restartStaticHoldTimerIfNeeded();
    }

    function syncStaticDeterministicFromProps() {
        if (!root._initialized || root.renderMode !== 0) {
            return;
        }
        root.cancelStaticTimersAndAnims();
        root.staticBakedTime = root.elapsedTime;
        root.staticColorStep = root.rotateColors ? Math.floor(root.clampedColorClock / root.slotDuration) : 0;

        if (root.paused && root.preset < 0 && root.autoSmoothBlend > 0.0005) {
            root.activeStaticSlot = 0;
            root.setSlotState(0, root.autoBaseIndex, root.staticColorStep, root.staticBakedTime, true, 1.0, 1, true);
            root.setSlotState(
                1,
                root.autoNextIndex,
                root.rotateColors ? (root.staticColorStep + 1) : root.staticColorStep,
                root.staticBakedTime,
                true,
                root.autoSmoothBlend,
                2,
                true
            );
            root.requestBake(true, true, false, false);
        } else {
            const sceneIdx = (root.preset < 0) ? root.autoBaseIndex : root.clampSceneIndex(root.preset);
            root.activeStaticSlot = 0;
            root.setSlotState(0, sceneIdx, root.staticColorStep, root.staticBakedTime, true, 1.0, 1, true);
            root.setSlotState(1, root.slot1Scene, 0, 0.0, false, 0.0, 0, false);
            root.slot1CloudAllocated = false;
            root._bakeSlot1 = false;
            root.requestBake(true, false, false, false);
        }
        root.restartStaticHoldTimerIfNeeded();
    }

    function rebakeActiveStaticInPlace() {
        if (!root._initialized || root.renderMode !== 0) {
            return;
        }
        staticRebakeDebounceTimer.restart();
    }

    function performInPlaceStaticBake() {
        if (!root._initialized || root.renderMode !== 0) {
            return;
        }
        const cur = root.activeStaticSlot;
        const other = 1 - cur;
        const otherAllocated = (other === 0 ? root.slot0Allocated : root.slot1Allocated);
        root.requestBake(cur === 0 || otherAllocated, cur === 1 || otherAllocated, false, false);
    }

    function startStaticTransition(nextScene: int, nextColorStep: int, nextTime: real) {
        if (!root._initialized || root.renderMode !== 0) {
            return;
        }
        if (root.paused) {
            root.cancelStaticTimersAndAnims();
            root.activeStaticSlot = 0;
            root.setSlotState(0, nextScene, nextColorStep, nextTime, true, 1.0, 1, true);
            root.setSlotState(1, root.slot1Scene, 0, 0.0, false, 0.0, 0, false);
            root.slot1CloudAllocated = false;
            root._bakeSlot1 = false;
            root.requestBake(true, false, false, false);
            return;
        }

        if (root._staticTransitionPending || staticFadeAnim.running) {
            root.completeStaticSwap();
        }
        staticHoldTimer.stop();
        staticRebakeDebounceTimer.stop();

        const incoming = 1 - root.activeStaticSlot;
        root._pendingIncomingSlot = incoming;
        root._staticTransitionPending = true;

        root.setSlotZ(root.activeStaticSlot, 1);
        root.setSlotOpacity(root.activeStaticSlot, 1.0);
        // Bake incoming slot at full opacity behind the active opaque slot to avoid opacity:0 culling
        root.setSlotState(incoming, nextScene, nextColorStep, nextTime, true, 1.0, 0, true);

        root.requestBake(incoming === 0, incoming === 1, false, true);
    }

    function triggerNextCycleScene() {
        if (root.preset >= 0) {
            return;
        }
        if (root.renderMode === 0) {
            const curScene = root.getSlotScene(root.activeStaticSlot);
            const nextScene = (curScene + 1) % root.sceneCount;
            root.cycleClock = (root.cycleSlot + 1) * root.slotDuration;
            if (root.rotateColors) {
                root.staticColorStep += 1;
            }
            if (root.speed > 0.001) {
                root.staticBakedTime += Math.min(root.slotHold, 30.0) * root.speed;
            }
            root.startStaticTransition(nextScene, root.staticColorStep, root.staticBakedTime);
            return;
        }
        if (root.inSlot < root.slotHold) {
            root.cycleClock = root.cycleSlot * root.slotDuration + root.slotHold;
        }
    }

    function advanceTime(dt: real) {
        root.elapsedTime += dt * root.speed;
        if (root.autoCycle) {
            root.cycleClock += dt;
        }
        if (root.rotateColors) {
            root.colorClock += dt;
        }
    }

    onWindowVisibleChanged: {
        if (root.windowVisible && root._initialized) {
            root._noiseLutBaked = false;
            root._normalStarsDirty = true;
            root._deflectStarsDirty = true;
            if (root.renderMode === 0) {
                root.performInPlaceStaticBake();
                root.restartStaticHoldTimerIfNeeded();
            } else {
                root.scheduleLiveRebake();
            }
        }
    }

    onVisibleChanged: {
        if (root.visible && root._initialized) {
            if (root.renderMode === 0) {
                root.performInPlaceStaticBake();
                root.restartStaticHoldTimerIfNeeded();
            } else {
                root.scheduleLiveRebake();
            }
        }
    }

    onShouldRunStaticHoldTimerChanged: root.restartStaticHoldTimerIfNeeded()

    onRenderModeChanged: {
        if (!root._initialized) {
            return;
        }
        if (root.renderMode === 0) {
            liveParamDebounceTimer.stop();
            root.syncStaticDeterministicFromProps();
        } else {
            if (root.preset >= 0) {
                root.manualBaseIndex = root.clampSceneIndex(root.preset);
                root.manualNextIndex = root.manualBaseIndex;
                root.manualBlend = 0.0;
            }
            root.releaseStaticSlots();
            root.scheduleLiveRebake();
        }
    }

    onFpsLimitChanged: {
        if (root._initialized && root.renderMode !== 0) {
            root.scheduleLiveRebake();
        }
    }

    onCloudScaleChanged: root.scheduleLiveRebake()
    onPhysWidthChanged: root.scheduleResizeRebake()
    onPhysHeightChanged: root.scheduleResizeRebake()
    onStarDensityChanged: root.scheduleStarRebake()
    onOffsetXChanged: root.scheduleStarRebake()
    onOffsetYChanged: root.scheduleStarRebake()

    onBrightnessChanged: root.scheduleInteractiveParamUpdate()
    onColorBalanceChanged: root.scheduleInteractiveParamUpdate()
    onColorBgChanged: root.scheduleInteractiveParamUpdate()
    onColorPrimaryChanged: root.scheduleInteractiveParamUpdate()
    onColorSecondaryChanged: root.scheduleInteractiveParamUpdate()
    onColorAccentChanged: root.scheduleInteractiveParamUpdate()

    onCycleBlendSecondsChanged: {
        if (!root._initialized) {
            return;
        }
        const isAuto = root.preset < 0;
        const trans = (isAuto ? root.autoSmoothBlend : root.manualBlend) > 0.0005
                      || root._staticTransitionPending
                      || staticFadeAnim.running;
        if (root.paused || trans) {
            root.scheduleActivePipelineUpdate();
        }
    }

    onCycleHoldSecondsChanged: {
        if (root.renderMode === 0) {
            if (root.paused) {
                root.syncStaticDeterministicFromProps();
            } else {
                root.restartStaticHoldTimerIfNeeded();
            }
        } else {
            root.scheduleLiveRebake();
        }
    }

    onNeedNormalStarsChanged: {
        if (!root.needNormalStars) {
            root._normalStarsDirty = true;
        } else if (root._normalStarsDirty) {
            const isStatic = root.renderMode === 0;
            root.requestBake(
                isStatic && root.slot0Allocated && root.slot0Scene !== 1,
                isStatic && root.slot1Allocated && root.slot1Scene !== 1,
                !isStatic,
                false
            );
        }
    }

    onNeedDeflectStarsChanged: {
        if (!root.needDeflectStars) {
            root._deflectStarsDirty = true;
        } else if (root._deflectStarsDirty) {
            const isStatic = root.renderMode === 0;
            root.requestBake(
                isStatic && root.slot0Allocated && root.slot0Scene === 1,
                isStatic && root.slot1Allocated && root.slot1Scene === 1,
                !isStatic,
                false
            );
        }
    }

    onNeedsHighFpsChanged: {
        if (root._initialized && root.needsHighFps) {
            fpsTimer.lastTickMs = Date.now();
            root.scheduleNextLiveTick(fpsTimer.lastTickMs);
        } else {
            fpsTimer.stop();
        }
    }
    onEffectiveFpsLimitChanged: {
        if (root._initialized && root.needsHighFps) {
            root.scheduleNextLiveTick(Date.now());
        }
    }
    onScreenPhaseFractionChanged: {
        if (root._initialized && root.needsHighFps) {
            root.scheduleNextLiveTick(Date.now());
        }
    }

    onInitialTimeChanged: {
        root.elapsedTime = root.initialTime;
        if (root.renderMode === 0 && root.paused) {
            root.syncStaticDeterministicFromProps();
        } else {
            root.scheduleLiveRebake();
        }
    }

    onInitialCycleTimeChanged: {
        root.cycleClock = root.initialCycleTime;
        if (root.renderMode === 0 && root.paused) {
            root.syncStaticDeterministicFromProps();
        } else {
            root.scheduleLiveRebake();
        }
    }

    onInitialColorTimeChanged: {
        root.colorClock = root.initialColorTime;
        if (root.renderMode === 0 && root.paused) {
            root.syncStaticDeterministicFromProps();
        } else {
            root.scheduleLiveRebake();
        }
    }

    onRotateColorsChanged: {
        const prevStep = root.staticColorStep;
        if (!root.rotateColors) {
            root.colorClock = root.initialColorTime;
            root.staticColorStep = 0;
        } else if (root.renderMode === 0 && root.paused) {
            root.staticColorStep = Math.floor(root.clampedColorClock / root.slotDuration);
        }
        if (root.renderMode === 0) {
            if (root.paused) {
                root.syncStaticDeterministicFromProps();
            } else {
                const curSlotStep = (root.activeStaticSlot === 0) ? root.slot0ColorStep : root.slot1ColorStep;
                if (root.staticColorStep !== prevStep || curSlotStep !== root.staticColorStep) {
                    root.performInPlaceStaticBake();
                }
                root.restartStaticHoldTimerIfNeeded();
            }
        } else {
            root.scheduleLiveRebake();
        }
    }

    onPausedChanged: {
        if (root.renderMode !== 0) {
            if (root.paused && manualFadeAnim.running) {
                manualFadeAnim.stop();
                root.manualLiveSlot = 1 - root.manualLiveSlot;
                root.manualBaseIndex = root.manualNextIndex;
                root.manualBlend = 0.0;
            }
            if (!root.paused) {
                root.scheduleLiveRebake();
            }
            return;
        }

        if (root.paused) {
            staticHoldTimer.stop();
            if (root._staticTransitionPending || staticFadeAnim.running) {
                root.completeStaticSwap();
            }
        } else {
            root.performInPlaceStaticBake();
            root.restartStaticHoldTimerIfNeeded();
        }
    }

    onActiveBaseIndexChanged: {
        if (root.renderMode !== 0 && (root.paused || !root.checkNeedsHighFps() || root.slotBlend <= 0.001)) {
            root.scheduleLiveRebake();
        }
    }

    onActiveNextIndexChanged: {
        if (root.renderMode !== 0 && root.isTransitioning && (root.paused || !root.checkNeedsHighFps())) {
            root.scheduleLiveRebake();
        }
    }

    onIsTransitioningChanged: {
        if (root.renderMode !== 0 && root.isTransitioning) {
            root.scheduleLiveRebake();
        }
    }

    onPresetChanged: {
        const isAuto = root.preset < 0;
        if (!root._initialized) {
            root.manualBaseIndex = root.clampSceneIndex(root.preset);
            root.manualNextIndex = root.manualBaseIndex;
            root.manualBlend = 0.0;
            root._wasAuto = isAuto;
            return;
        }

        if (root.renderMode === 0) {
            if (isAuto) {
                if (!root._wasAuto) {
                    const curScene = root.getSlotScene(root.activeStaticSlot);
                    root.cycleClock = curScene * root.slotDuration;
                }
                root._wasAuto = true;
                if (root.paused) {
                    root.syncStaticDeterministicFromProps();
                } else {
                    root.restartStaticHoldTimerIfNeeded();
                }
                return;
            }

            const staticTarget = root.clampSceneIndex(root.preset);
            const curStaticScene = root.getSlotScene(root.activeStaticSlot);
            root.manualBaseIndex = staticTarget;
            root.manualNextIndex = staticTarget;
            root.manualBlend = 0.0;
            root._wasAuto = false;
            if (root.paused) {
                root.syncStaticDeterministicFromProps();
            } else if (staticTarget !== curStaticScene) {
                root.startStaticTransition(staticTarget, root.staticColorStep, root.staticBakedTime);
            } else {
                root.restartStaticHoldTimerIfNeeded();
            }
            return;
        }

        if (isAuto) {
            manualFadeAnim.stop();
            if (!root._wasAuto) {
                root.cycleClock = root.manualBaseIndex * root.slotDuration;
            }
            root.manualBlend = 0.0;
            root._wasAuto = true;
            root.scheduleLiveRebake();
            return;
        }

        const targetIdx = root.clampSceneIndex(root.preset);
        const startIdx = root._wasAuto
                         ? (root.autoSmoothBlend >= 0.5 ? root.autoNextIndex : root.autoBaseIndex)
                         : root.manualBaseIndex;
        if (root._wasAuto) {
            root.manualLiveSlot = (root.autoSmoothBlend >= 0.5)
                                  ? (1 - (root.cycleSlot % 2))
                                  : (root.cycleSlot % 2);
        }
        root._wasAuto = false;

        if (!root.paused && targetIdx !== startIdx && root.slotBlend > 0.001) {
            manualFadeAnim.stop();
            root.manualBaseIndex = startIdx;
            root.manualNextIndex = targetIdx;
            root.manualBlend = 0.0;
            manualFadeAnim.duration = Math.max(50, Math.round(root.slotBlend * 1000));
            manualFadeAnim.start();
        } else {
            manualFadeAnim.stop();
            root.manualBaseIndex = targetIdx;
            root.manualNextIndex = targetIdx;
            root.manualBlend = 0.0;
        }
        root.scheduleLiveRebake();
    }

    onStaticFadeProgressChanged: {
        if (staticFadeAnim.running) {
            root.setSlotOpacity(root._pendingIncomingSlot, root.staticFadeProgress);
        }
    }

    Component.onCompleted: {
        const isAuto = root.preset < 0;
        root.manualBaseIndex = root.clampSceneIndex(root.preset);
        root.manualNextIndex = root.manualBaseIndex;
        root.manualBlend = 0.0;
        root._wasAuto = isAuto;
        root._initialized = true;

        if (root.renderMode === 0) {
            root.syncStaticDeterministicFromProps();
        } else {
            root.scheduleLiveRebake();
        }
        if (root.needsHighFps) {
            fpsTimer.lastTickMs = Date.now();
            root.scheduleNextLiveTick(fpsTimer.lastTickMs);
        }
    }

    NumberAnimation {
        id: manualFadeAnim
        target: root
        property: "manualBlend"
        from: 0.0
        to: 1.0
        easing.type: Easing.InOutSine
        onFinished: {
            root.manualLiveSlot = 1 - root.manualLiveSlot;
            root.manualBaseIndex = root.manualNextIndex;
            root.manualBlend = 0.0;
        }
    }

    NumberAnimation {
        id: staticFadeAnim
        target: root
        property: "staticFadeProgress"
        from: 0.0
        to: 1.0
        easing.type: Easing.InOutSine
        onFinished: {
            root.completeStaticSwap();
        }
    }

    FrameAnimation {
        id: bakeFrameAnim
        running: root.bakeActive
                 && root.visible
                 && root.windowVisible
                 && root.physWidth > 1
                 && root.physHeight > 1
        onTriggered: root.advanceBakeStage()
    }

    Timer {
        id: staticRebakeDebounceTimer
        interval: 120
        repeat: false
        onTriggered: root.performInPlaceStaticBake()
    }

    Timer {
        id: starRebakeDebounceTimer
        interval: 120
        repeat: false
        onTriggered: root.performStarsAndActiveRebake()
    }

    Timer {
        id: resizeRebakeDebounceTimer
        interval: 120
        repeat: false
        onTriggered: root.performStarsAndActiveRebake()
    }

    Timer {
        id: liveParamDebounceTimer
        interval: 100
        repeat: false
        onTriggered: {
            if (root.renderMode !== 0 && !root.checkNeedsHighFps()) {
                root.scheduleLiveRebake();
            }
        }
    }

    Timer {
        id: staticHoldTimer
        interval: Math.max(1000, Math.round(root.slotHold * 1000))
        repeat: false
        onTriggered: {
            if (!root.shouldRunStaticHoldTimer) {
                return;
            }
            let nextScene = root.getSlotScene(root.activeStaticSlot);
            if (root.autoCycle) {
                root.cycleClock = (root.cycleSlot + 1) * root.slotDuration;
                nextScene = root.autoBaseIndex;
            }
            if (root.rotateColors) {
                root.staticColorStep += 1;
            }
            if (root.speed > 0.001) {
                root.staticBakedTime += root.slotHold * root.speed;
            }
            root.startStaticTransition(nextScene, root.staticColorStep, root.staticBakedTime);
        }
    }

    // Shared 256x256 4-channel Noise LUT (baked once per window lifetime)
    ShaderEffect {
        id: noiseLutShader
        width: 256
        height: 256
        z: -20
        visible: true
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false
        fragmentShader: root.noiseLutShaderUrl

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView noise LUT shader error:", log);
            }
        }
    }

    ShaderEffectSource {
        id: noiseLutSource
        width: 1
        height: 1
        z: -10
        visible: true
        opacity: 1.0
        sourceItem: noiseLutShader
        hideSource: true
        live: root.bakeStage === 5
        smooth: true
        mipmap: false
        wrapMode: ShaderEffectSource.Repeat
        textureSize: Qt.size(256, 256)
    }

    // Shared native-resolution starfield caches (normal and Event Horizon deflected)
    ShaderEffect {
        id: starBakeNormalShader
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        z: -20
        visible: root.needNormalStars
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uStarDensity: root.starDensity
        readonly property real uDeflect: 0.0
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)

        fragmentShader: root.starsBakeShaderUrl

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView normal stars bake error:", log);
            }
        }
    }

    ShaderEffectSource {
        id: starBakeNormal
        width: 1
        height: 1
        z: -10
        visible: true
        opacity: 1.0
        sourceItem: starBakeNormalShader
        hideSource: true
        live: root.bakeStage === 4 && root.needNormalStars
        smooth: false
        mipmap: false
        textureSize: (root.needNormalStars && root.physWidth > 1 && root.physHeight > 1)
                     ? Qt.size(root.physWidth, root.physHeight)
                     : Qt.size(1, 1)
    }

    ShaderEffect {
        id: starBakeDeflectedShader
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        z: -20
        visible: root.needDeflectStars
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uStarDensity: root.starDensity
        readonly property real uDeflect: 1.0
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)

        fragmentShader: root.starsBakeShaderUrl

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView deflected stars bake error:", log);
            }
        }
    }

    ShaderEffectSource {
        id: starBakeDeflected
        width: 1
        height: 1
        z: -10
        visible: true
        opacity: 1.0
        sourceItem: starBakeDeflectedShader
        hideSource: true
        live: root.bakeStage === 4 && root.needDeflectStars
        smooth: false
        mipmap: false
        textureSize: (root.needDeflectStars && root.physWidth > 1 && root.physHeight > 1)
                     ? Qt.size(root.physWidth, root.physHeight)
                     : Qt.size(1, 1)
    }

    // Mode B (Live) ping-pong cloud passes + direct upscaled visual layers (no full-4K composite)
    ShaderEffect {
        id: liveSlot0CloudShader
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        z: -20
        visible: root.liveSlot0Active
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uTime: root.elapsedTime
        readonly property real uBrightness: root.brightness
        readonly property real uStarDensity: root.starDensity
        readonly property real uColorBalance: root.colorBalance
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property color uColorBg: root.effectiveColorBg
        readonly property color uColorPrimary: root.effectiveLinearPrimary
        readonly property color uColorSecondary: root.effectiveLinearSecondary
        readonly property color uColorAccent: root.effectiveLinearAccent
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)
        readonly property real uOpaqueOutput: 1.0
        readonly property var uNoiseTex: noiseLutSource

        fragmentShader: root.shaderUrls[root.liveSlot0Scene]

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView live slot0 cloud error:", log);
            }
        }
    }

    ShaderEffectSource {
        id: liveSlot0CloudSource
        width: 1
        height: 1
        z: -10
        visible: true
        opacity: 1.0
        sourceItem: liveSlot0CloudShader
        hideSource: true
        live: root.isLiveMode && root._bakeLiveClouds && root.liveSlot0Active && root.bakeStage === 3
        smooth: true
        mipmap: false
        textureSize: (root.liveSlot0Active && root.physWidth > 1 && root.physHeight > 1)
                     ? Qt.size(root.liveCloudWidth, root.liveCloudHeight)
                     : Qt.size(1, 1)
    }

    ShaderEffect {
        id: liveSlot1CloudShader
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        z: -20
        visible: root.liveSlot1Active
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uTime: root.elapsedTime
        readonly property real uBrightness: root.brightness
        readonly property real uStarDensity: root.starDensity
        readonly property real uColorBalance: root.colorBalance
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property color uColorBg: root.effectiveColorBg
        readonly property color uColorPrimary: root.effectiveLinearPrimary
        readonly property color uColorSecondary: root.effectiveLinearSecondary
        readonly property color uColorAccent: root.effectiveLinearAccent
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)
        readonly property real uOpaqueOutput: 1.0
        readonly property var uNoiseTex: noiseLutSource

        fragmentShader: root.shaderUrls[root.liveSlot1Scene]

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView live slot1 cloud error:", log);
            }
        }
    }

    ShaderEffectSource {
        id: liveSlot1CloudSource
        width: 1
        height: 1
        z: -10
        visible: true
        opacity: 1.0
        sourceItem: liveSlot1CloudShader
        hideSource: true
        live: root.isLiveMode && root._bakeLiveClouds && root.liveSlot1Active && root.bakeStage === 3
        smooth: true
        mipmap: false
        textureSize: (root.liveSlot1Active && root.physWidth > 1 && root.physHeight > 1)
                     ? Qt.size(root.liveCloudWidth, root.liveCloudHeight)
                     : Qt.size(1, 1)
    }

    ShaderEffect {
        id: liveCloudDisplay
        anchors.fill: parent
        z: 1
        visible: root.isLiveMode && (root.liveSlot0Active || root.liveSlot1Active)
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uBlend: root.isTransitioning ? root.activeBlend : 0.0
        readonly property var uBaseTex: root.activeLiveSlot === 0 ? liveSlot0CloudSource : liveSlot1CloudSource
        readonly property var uNextTex: root.activeLiveSlot === 0 ? liveSlot1CloudSource : liveSlot0CloudSource

        fragmentShader: root.cloudBlitShaderUrl

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView live cloud display error:", log);
            }
        }
    }

    // Mode A (Static) ping-pong offscreen cloud sources & display composites
    ShaderEffect {
        id: slot0CloudShader
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        z: -20
        visible: root.isStaticMode && root.slot0CloudAllocated
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uTime: root.slot0Time
        readonly property real uBrightness: root.brightness
        readonly property real uStarDensity: root.starDensity
        readonly property real uColorBalance: root.colorBalance
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property color uColorBg: root.colorForStaticStep(root.colorBg, root.slot0ColorStep)
        readonly property color uColorPrimary: root.linearColorForStaticStep(root.colorPrimary, root.slot0ColorStep)
        readonly property color uColorSecondary: root.linearColorForStaticStep(root.colorSecondary, root.slot0ColorStep)
        readonly property color uColorAccent: root.linearColorForStaticStep(root.colorAccent, root.slot0ColorStep)
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)
        readonly property real uOpaqueOutput: 0.0
        readonly property var uNoiseTex: noiseLutSource

        fragmentShader: root.shaderUrls[root.slot0Scene]

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView slot0 cloud error:", log);
            }
        }
    }

    ShaderEffectSource {
        id: slot0CloudSource
        width: 1
        height: 1
        z: -10
        visible: true
        opacity: 1.0
        sourceItem: slot0CloudShader
        hideSource: true
        live: root.isStaticMode && root._bakeSlot0 && root.bakeStage === 3
        smooth: false
        mipmap: false
        textureSize: (root.isStaticMode && root.slot0CloudAllocated && root.physWidth > 1 && root.physHeight > 1)
                     ? Qt.size(root.physWidth, root.physHeight)
                     : Qt.size(1, 1)
    }

    ShaderEffect {
        id: slot0Composite
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        z: -20
        visible: root.isStaticMode && root.slot0Allocated
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uTime: root.slot0Time
        readonly property real uBrightness: root.brightness
        readonly property real uColorBalance: root.colorBalance
        readonly property real uSceneMode: root.slot0Scene
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property color uColorBg: root.colorForStaticStep(root.colorBg, root.slot0ColorStep)
        readonly property color uColorPrimary: root.linearColorForStaticStep(root.colorPrimary, root.slot0ColorStep)
        readonly property color uColorSecondary: root.linearColorForStaticStep(root.colorSecondary, root.slot0ColorStep)
        readonly property color uColorAccent: root.linearColorForStaticStep(root.colorAccent, root.slot0ColorStep)
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)
        readonly property real uTwinkleEnabled: 0.0
        readonly property var uCloudTex: slot0CloudSource
        readonly property var uStarsTex: root.slot0Scene === 1 ? starBakeDeflected : starBakeNormal

        fragmentShader: root.compositeShaderUrl

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView slot0 composite error:", log);
            }
        }
    }

    ShaderEffect {
        id: slot1CloudShader
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        z: -20
        visible: root.isStaticMode && root.slot1CloudAllocated
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uTime: root.slot1Time
        readonly property real uBrightness: root.brightness
        readonly property real uStarDensity: root.starDensity
        readonly property real uColorBalance: root.colorBalance
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property color uColorBg: root.colorForStaticStep(root.colorBg, root.slot1ColorStep)
        readonly property color uColorPrimary: root.linearColorForStaticStep(root.colorPrimary, root.slot1ColorStep)
        readonly property color uColorSecondary: root.linearColorForStaticStep(root.colorSecondary, root.slot1ColorStep)
        readonly property color uColorAccent: root.linearColorForStaticStep(root.colorAccent, root.slot1ColorStep)
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)
        readonly property real uOpaqueOutput: 0.0
        readonly property var uNoiseTex: noiseLutSource

        fragmentShader: root.shaderUrls[root.slot1Scene]

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView slot1 cloud error:", log);
            }
        }
    }

    ShaderEffectSource {
        id: slot1CloudSource
        width: 1
        height: 1
        z: -10
        visible: true
        opacity: 1.0
        sourceItem: slot1CloudShader
        hideSource: true
        live: root.isStaticMode && root._bakeSlot1 && root.bakeStage === 3
        smooth: false
        mipmap: false
        textureSize: (root.isStaticMode && root.slot1CloudAllocated && root.physWidth > 1 && root.physHeight > 1)
                     ? Qt.size(root.physWidth, root.physHeight)
                     : Qt.size(1, 1)
    }

    ShaderEffect {
        id: slot1Composite
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        z: -20
        visible: root.isStaticMode && root.slot1Allocated
        opacity: 1.0
        blending: false
        supportsAtlasTextures: false

        readonly property real uTime: root.slot1Time
        readonly property real uBrightness: root.brightness
        readonly property real uColorBalance: root.colorBalance
        readonly property real uSceneMode: root.slot1Scene
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property color uColorBg: root.colorForStaticStep(root.colorBg, root.slot1ColorStep)
        readonly property color uColorPrimary: root.linearColorForStaticStep(root.colorPrimary, root.slot1ColorStep)
        readonly property color uColorSecondary: root.linearColorForStaticStep(root.colorSecondary, root.slot1ColorStep)
        readonly property color uColorAccent: root.linearColorForStaticStep(root.colorAccent, root.slot1ColorStep)
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)
        readonly property real uTwinkleEnabled: 0.0
        readonly property var uCloudTex: slot1CloudSource
        readonly property var uStarsTex: root.slot1Scene === 1 ? starBakeDeflected : starBakeNormal

        fragmentShader: root.compositeShaderUrl

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView slot1 composite error:", log);
            }
        }
    }

    // Opaque deep-space fallback background before first frame completes
    Rectangle {
        anchors.fill: parent
        z: -5
        visible: !root._initialBakeComplete
        color: root.isStaticMode ? root.activeStaticBgColor : root.effectiveColorBg
    }

    // Mode B star sprites + compact Event Horizon shadow/photon-ring overlay
    StarFieldSprites {
        id: liveStarSprites
        anchors.fill: parent
        z: 3
        visible: root.isLiveMode
        active: root.isLiveMode && root.visible && root.windowVisible
        starDensity: root.starDensity
        brightness: root.brightness
        offsetX: root.offsetX
        offsetY: root.offsetY
        colorSecondary: root.effectiveColorSecondary
        colorAccent: root.effectiveColorAccent
        elapsedTime: root.elapsedTime
        twinkleEnabled: root.speed > 0.001
    }

    ShaderEffect {
        id: liveEventHorizonRing

        readonly property real clampedOx: Math.max(-1.5, Math.min(1.5, root.offsetX))
        readonly property real clampedOy: Math.max(-1.5, Math.min(1.5, root.offsetY))
        readonly property int rawBoxSize: Math.max(2, Math.ceil(root.height * 0.52))
        readonly property int rawX: Math.round(root.width * (0.5 + 0.5 * clampedOx) - rawBoxSize * 0.5)
        readonly property int rawY: Math.round(root.height * (0.5 - 0.5 * clampedOy) - rawBoxSize * 0.5)
        readonly property int clampedLeft: Math.max(0, Math.min(Math.round(root.width), rawX))
        readonly property int clampedTop: Math.max(0, Math.min(Math.round(root.height), rawY))
        readonly property int clampedRight: Math.max(clampedLeft, Math.min(Math.round(root.width), rawX + rawBoxSize))
        readonly property int clampedBottom: Math.max(clampedTop, Math.min(Math.round(root.height), rawY + rawBoxSize))
        readonly property int clampedW: clampedRight - clampedLeft
        readonly property int clampedH: clampedBottom - clampedTop

        x: clampedLeft
        y: clampedTop
        width: Math.max(1, clampedW)
        height: Math.max(1, clampedH)
        z: 4
        visible: root.showLiveEhRing && clampedW > 0 && clampedH > 0
        opacity: root.liveEhOpacity
        supportsAtlasTextures: false

        readonly property real uBrightness: root.brightness
        readonly property real uColorBalance: root.colorBalance
        readonly property vector2d uResolution: Qt.vector2d(root.physWidth, root.physHeight)
        readonly property color uColorPrimary: root.effectiveLinearPrimary
        readonly property color uColorSecondary: root.effectiveLinearSecondary
        readonly property color uColorAccent: root.effectiveLinearAccent
        readonly property vector2d uOffset: Qt.vector2d(root.offsetX, root.offsetY)
        readonly property vector4d uBoxNorm: Qt.vector4d(
            clampedLeft / Math.max(1.0, root.width),
            clampedTop / Math.max(1.0, root.height),
            width / Math.max(1.0, root.width),
            height / Math.max(1.0, root.height)
        )
        readonly property var uCloudTex: root.ehOnSlot0 ? liveSlot0CloudSource : liveSlot1CloudSource

        fragmentShader: root.eventHorizonRingShaderUrl

        onStatusChanged: {
            if (status === ShaderEffect.Error) {
                console.warn("CosmicShaderView event horizon ring error:", log);
            }
        }
    }

    // Mode A visual layers (cached native-res static textures)
    ShaderEffectSource {
        id: staticSlot0
        anchors.fill: parent
        z: root.slot0Z
        visible: root.isStaticMode && root.slot0Visible
        opacity: root.slot0Opacity
        sourceItem: slot0Composite
        hideSource: true
        live: root.isStaticMode && root._bakeSlot0 && root.bakeStage === 2
        smooth: false
        mipmap: false
        textureSize: (root.isStaticMode && root.slot0Allocated && root.physWidth > 1 && root.physHeight > 1)
                     ? Qt.size(root.physWidth, root.physHeight)
                     : Qt.size(1, 1)
    }

    ShaderEffectSource {
        id: staticSlot1
        anchors.fill: parent
        z: root.slot1Z
        visible: root.isStaticMode && root.slot1Visible
        opacity: root.slot1Opacity
        sourceItem: slot1Composite
        hideSource: true
        live: root.isStaticMode && root._bakeSlot1 && root.bakeStage === 2
        smooth: false
        mipmap: false
        textureSize: (root.isStaticMode && root.slot1Allocated && root.physWidth > 1 && root.physHeight > 1)
                     ? Qt.size(root.physWidth, root.physHeight)
                     : Qt.size(1, 1)
    }

    Timer {
        id: fpsTimer
        property double lastTickMs: 0

        interval: 33
        repeat: false

        onTriggered: {
            if (!root.needsHighFps) {
                return;
            }
            const now = Date.now();
            const dt = Math.min(Math.max((now - lastTickMs) / 1000.0, 0.0), 0.1);
            lastTickMs = now;
            root.stepLiveFrame(dt);
            root.scheduleNextLiveTick(Date.now());
        }
    }

    Timer {
        id: cycleTickTimer
        property double lastTickMs: 0

        interval: 250
        repeat: true
        running: root.needsLowFpsCycleTick

        onRunningChanged: {
            if (running) {
                lastTickMs = Date.now();
            }
        }

        onTriggered: {
            const now = Date.now();
            const dt = Math.min(Math.max((now - lastTickMs) / 1000.0, 0.0), 1.0);
            lastTickMs = now;
            if (root.autoCycle) {
                root.cycleClock += dt;
            }
            if (root.rotateColors) {
                root.colorClock += dt;
                root.scheduleLiveRebake();
            }
        }
    }
}
