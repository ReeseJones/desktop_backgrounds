.pragma library

var GRID_HZ = 60.0;
var SLOT_MS = 1000.0 / GRID_HZ;

var _nextId = 0;
var _leaderId = 0;
var _subscribers = [];

function allocId() {
    _nextId += 1;
    return _nextId;
}

function _clampFps(fps) {
    if (!isFinite(fps) || fps <= 0 || fps > GRID_HZ) {
        return GRID_HZ;
    }
    if (fps < 1) {
        return 1;
    }
    return fps;
}

function _findIndex(id) {
    for (var i = 0; i < _subscribers.length; ++i) {
        if (_subscribers[i].id === id) {
            return i;
        }
    }
    return -1;
}

function _scheduleLeader(nowMs) {
    if (_subscribers.length === 0) {
        _leaderId = 0;
        return;
    }
    var leaderIdx = _findIndex(_leaderId);
    if (leaderIdx < 0) {
        leaderIdx = 0;
        _leaderId = _subscribers[0].id;
    }
    var minSlot = Infinity;
    for (var i = 0; i < _subscribers.length; ++i) {
        var slot = Math.floor(_subscribers[i].nextSlot);
        if (slot < minSlot) {
            minSlot = slot;
        }
    }
    var delayMs = Math.max(4, Math.ceil(minSlot * SLOT_MS - nowMs));
    _subscribers[leaderIdx].armTimer(delayMs);
}

function register(id, fps, onTick, armTimer, stopTimer) {
    var nowMs = Date.now();
    var clampedFps = _clampFps(fps);
    var slotStep = GRID_HZ / clampedFps;
    var nowSlot = nowMs / SLOT_MS;
    var nextSlot = (Math.floor(nowSlot / slotStep) + 1) * slotStep;
    var idx = _findIndex(id);

    if (idx >= 0) {
        var existing = _subscribers[idx];
        existing.fps = clampedFps;
        existing.slotStep = slotStep;
        existing.nextSlot = nextSlot;
        existing.onTick = onTick;
        existing.armTimer = armTimer;
        existing.stopTimer = stopTimer;
    } else {
        _subscribers.push({
            id: id,
            fps: clampedFps,
            slotStep: slotStep,
            lastTickMs: nowMs,
            nextSlot: nextSlot,
            onTick: onTick,
            armTimer: armTimer,
            stopTimer: stopTimer
        });
    }

    if (_leaderId === 0 || _findIndex(_leaderId) < 0) {
        _leaderId = id;
    }
    _scheduleLeader(nowMs);
}

function updateFps(id, fps) {
    var idx = _findIndex(id);
    if (idx < 0) {
        return;
    }
    var clampedFps = _clampFps(fps);
    var sub = _subscribers[idx];
    if (sub.fps === clampedFps) {
        return;
    }
    var nowMs = Date.now();
    var nowSlot = nowMs / SLOT_MS;
    sub.fps = clampedFps;
    sub.slotStep = GRID_HZ / clampedFps;
    sub.nextSlot = (Math.floor(nowSlot / sub.slotStep) + 1) * sub.slotStep;
    _scheduleLeader(nowMs);
}

function unregister(id) {
    var idx = _findIndex(id);
    if (idx < 0) {
        return;
    }
    var removed = _subscribers.splice(idx, 1)[0];
    removed.stopTimer();
    if (removed.id === _leaderId) {
        _leaderId = _subscribers.length > 0 ? _subscribers[0].id : 0;
    }
    if (_subscribers.length > 0) {
        _scheduleLeader(Date.now());
    }
}

function onLeaderTimerFired(id) {
    if (_subscribers.length === 0) {
        _leaderId = 0;
        return;
    }
    if (id !== _leaderId && _findIndex(_leaderId) >= 0) {
        return;
    }

    var nowMs = Date.now();
    // Allow 2 ms tolerance so slightly early QTimer wakeups don't miss a grid slot and spin
    var currentSlot = Math.floor((nowMs + 2.0) / SLOT_MS);
    var due = [];

    for (var i = 0; i < _subscribers.length; ++i) {
        var sub = _subscribers[i];
        var targetSlot = Math.floor(sub.nextSlot);
        if (targetSlot <= currentSlot) {
            var rawDt = Math.max(0.0, (nowMs - sub.lastTickMs) / 1000.0);
            var dt = Math.min(rawDt, 0.1);
            sub.lastTickMs = nowMs;

            if (currentSlot - targetSlot > 120) {
                sub.nextSlot = (Math.floor((nowMs / SLOT_MS) / sub.slotStep) + 1) * sub.slotStep;
            } else {
                sub.nextSlot += sub.slotStep;
                if (Math.floor(sub.nextSlot) <= currentSlot) {
                    sub.nextSlot = (Math.floor((nowMs / SLOT_MS) / sub.slotStep) + 1) * sub.slotStep;
                }
            }
            due.push({ sub: sub, dt: dt });
        }
    }

    for (var j = 0; j < due.length; ++j) {
        var entry = due[j];
        if (_findIndex(entry.sub.id) >= 0) {
            entry.sub.onTick(entry.dt);
        }
    }

    if (_subscribers.length > 0) {
        _scheduleLeader(Date.now());
    } else {
        _leaderId = 0;
    }
}
