/*
    SPDX-FileCopyrightText: 2026 Reese Jones <reesedrjones@gmail.com>
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Particles

Item {
    id: root

    property bool active: true
    property real starDensity: 1.0
    property real brightness: 1.0
    property real offsetX: 0.0
    property real offsetY: 0.0
    property color colorSecondary: "#8c24e0"
    property color colorAccent: "#0ee8ff"
    property real elapsedTime: 0.0
    property bool twinkleEnabled: true

    property int _buildStage: 0
    property bool _hasBuiltOnce: false
    property bool _initialized: false

    readonly property color pureWhiteColor: "#f5f8ff"
    readonly property color coolAccentColor: Qt.rgba(
        0.86 * 0.45 + root.colorAccent.r * 0.55,
        0.94 * 0.45 + root.colorAccent.g * 0.55,
        1.00 * 0.45 + root.colorAccent.b * 0.55,
        1.0
    )
    readonly property color softSecondaryColor: Qt.rgba(
        0.90 * 0.60 + root.colorSecondary.r * 0.40,
        0.86 * 0.60 + root.colorSecondary.g * 0.40,
        1.00 * 0.60 + root.colorSecondary.b * 0.40,
        1.0
    )
    readonly property real brightScale: Math.max(0.45, Math.min(1.5, root.brightness))
    readonly property real twinkleWaveA: root.twinkleEnabled
                                         ? (0.90 + 0.10 * Math.sin(root.elapsedTime * 1.45))
                                         : 1.0
    readonly property real twinkleWaveB: root.twinkleEnabled
                                         ? (0.88 + 0.12 * Math.sin(root.elapsedTime * 1.95 + 1.7))
                                         : 1.0
    readonly property real twinkleWaveC: root.twinkleEnabled
                                         ? (0.87 + 0.13 * Math.sin(root.elapsedTime * 2.35 + 3.4))
                                         : 1.0
    readonly property real twinkleWaveD: root.twinkleEnabled
                                         ? (0.89 + 0.11 * Math.sin(root.elapsedTime * 1.15 + 4.9))
                                         : 1.0

    function hashSeed(seedBase: int, idx: int): real {
        let t = (seedBase + idx * 0x6D2B79F5) | 0;
        t = Math.imul(t ^ (t >>> 15), t | 1);
        t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296.0;
    }

    function populateParticles(particles: list<particle>, seedBase: int, minSize: real, maxSize: real, minAlpha: real, maxAlpha: real) {
        const w = Math.max(1.0, root.width);
        const h = Math.max(1.0, root.height);
        const scaleFactor = Math.max(0.85, Math.min(2.0, h / 720.0));
        const clampedOx = Math.max(-1.5, Math.min(1.5, root.offsetX));
        const clampedOy = Math.max(-1.5, Math.min(1.5, root.offsetY));
        const shiftX = clampedOx * 0.5 * w;
        const shiftY = -clampedOy * 0.5 * h;

        for (let i = 0; i < particles.length; ++i) {
            const p = particles[i];
            const rx = root.hashSeed(seedBase, i * 4);
            const ry = root.hashSeed(seedBase, i * 4 + 1);
            const rMag = root.hashSeed(seedBase, i * 4 + 2);
            const mag = Math.pow(rMag, 3.2);

            const px = (((rx * w + shiftX) % w) + w) % w;
            const py = (((ry * h + shiftY) % h) + h) % h;
            const starSize = (minSize + (maxSize - minSize) * mag) * scaleFactor;

            p.initialX = px;
            p.initialY = py;
            p.x = px;
            p.y = py;
            p.initialVX = 0.0;
            p.initialVY = 0.0;
            p.initialAX = 0.0;
            p.initialAY = 0.0;
            p.vx = 0.0;
            p.vy = 0.0;
            p.ax = 0.0;
            p.ay = 0.0;
            p.startSize = starSize;
            p.endSize = starSize;
            p.alpha = minAlpha + (maxAlpha - minAlpha) * (0.18 + 0.82 * mag);
            p.update = true;
        }
    }

    function burstAllStars() {
        const dens = Math.max(0.1, Math.min(2.5, root.starDensity));
        const whiteCount = Math.max(1, Math.round(680 * dens));
        const accentCount = Math.max(1, Math.round(240 * dens));
        const secondaryCount = Math.max(1, Math.round(140 * dens));
        const spikeCount = Math.max(1, Math.round(9 * dens));

        whiteEmitter.burst(whiteCount);
        accentEmitter.burst(accentCount);
        secondaryEmitter.burst(secondaryCount);
        spikeEmitter.burst(spikeCount);
    }

    function rebuildStars() {
        if (!root._initialized || !root.active || root.width <= 1 || root.height <= 1) {
            return;
        }
        starSystem.paused = false;
        if (root._hasBuiltOnce) {
            starSystem.reset();
            // Wait 1 frame for reset() to flush before bursting, then 2 frames before pause
            root._buildStage = 4;
        } else {
            root._hasBuiltOnce = true;
            root.burstAllStars();
            root._buildStage = 3;
        }
    }

    function advanceBuildStage() {
        if (root._buildStage === 4) {
            root.burstAllStars();
            root._buildStage = 3;
        } else if (root._buildStage > 1) {
            root._buildStage -= 1;
        } else {
            root._buildStage = 0;
            starSystem.paused = true;
        }
    }

    function scheduleRebuild() {
        if (!root._initialized) {
            return;
        }
        if (!root.active) {
            rebuildDebounceTimer.stop();
            root._buildStage = 0;
            starSystem.reset();
            return;
        }
        if (root.width > 1 && root.height > 1) {
            if (!root._hasBuiltOnce) {
                rebuildDebounceTimer.stop();
                root.rebuildStars();
            } else {
                rebuildDebounceTimer.restart();
            }
        }
    }

    onActiveChanged: {
        if (root.active) {
            root.rebuildStars();
        } else {
            rebuildDebounceTimer.stop();
            root._buildStage = 0;
            starSystem.reset();
        }
    }
    onWidthChanged: root.scheduleRebuild()
    onHeightChanged: root.scheduleRebuild()
    onStarDensityChanged: root.scheduleRebuild()
    onOffsetXChanged: root.scheduleRebuild()
    onOffsetYChanged: root.scheduleRebuild()

    Component.onCompleted: {
        root._initialized = true;
        if (root.active && root.width > 1 && root.height > 1) {
            root.rebuildStars();
        }
    }

    Timer {
        id: rebuildDebounceTimer
        interval: 80
        repeat: false
        onTriggered: root.rebuildStars()
    }

    FrameAnimation {
        id: freezeAnim
        running: root._buildStage > 0 && root.active
        onTriggered: root.advanceBuildStage()
    }

    ParticleSystem {
        id: starSystem
        anchors.fill: parent
        running: root.active
        paused: false
    }

    Emitter {
        id: whiteEmitter
        system: starSystem
        group: "white"
        emitRate: 0
        lifeSpan: Emitter.InfiniteLife
        enabled: true
        x: 0
        y: 0
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        onEmitParticles: (particles) => root.populateParticles(particles, 1013904223, 3.8, 15.0, 0.22, 0.88)
    }

    Emitter {
        id: accentEmitter
        system: starSystem
        group: "accent"
        emitRate: 0
        lifeSpan: Emitter.InfiniteLife
        enabled: true
        x: 0
        y: 0
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        onEmitParticles: (particles) => root.populateParticles(particles, 1664525, 4.2, 17.0, 0.24, 0.90)
    }

    Emitter {
        id: secondaryEmitter
        system: starSystem
        group: "secondary"
        emitRate: 0
        lifeSpan: Emitter.InfiniteLife
        enabled: true
        x: 0
        y: 0
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        onEmitParticles: (particles) => root.populateParticles(particles, 22695477, 4.2, 16.0, 0.22, 0.86)
    }

    Emitter {
        id: spikeEmitter
        system: starSystem
        group: "spikes"
        emitRate: 0
        lifeSpan: Emitter.InfiniteLife
        enabled: true
        x: 0
        y: 0
        width: Math.max(1, root.width)
        height: Math.max(1, root.height)
        onEmitParticles: (particles) => root.populateParticles(particles, 1103515245, 24.0, 48.0, 0.55, 0.96)
    }

    ImageParticle {
        id: whiteStars
        anchors.fill: parent
        system: starSystem
        groups: ["white"]
        source: Qt.resolvedUrl("../images/star_soft.png")
        color: root.pureWhiteColor
        entryEffect: ImageParticle.None
        opacity: Math.min(1.0, root.brightScale * root.twinkleWaveA)
    }

    ImageParticle {
        id: accentStars
        anchors.fill: parent
        system: starSystem
        groups: ["accent"]
        source: Qt.resolvedUrl("../images/star_soft.png")
        color: root.coolAccentColor
        entryEffect: ImageParticle.None
        opacity: Math.min(1.0, root.brightScale * root.twinkleWaveB)
    }

    ImageParticle {
        id: secondaryStars
        anchors.fill: parent
        system: starSystem
        groups: ["secondary"]
        source: Qt.resolvedUrl("../images/star_soft.png")
        color: root.softSecondaryColor
        entryEffect: ImageParticle.None
        opacity: Math.min(1.0, root.brightScale * root.twinkleWaveC)
    }

    ImageParticle {
        id: spikeStars
        anchors.fill: parent
        system: starSystem
        groups: ["spikes"]
        source: Qt.resolvedUrl("../images/star_spike.png")
        color: root.pureWhiteColor
        entryEffect: ImageParticle.None
        opacity: Math.min(1.0, root.brightScale * root.twinkleWaveD)
    }
}
