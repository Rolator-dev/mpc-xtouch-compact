-- Behringer X-Touch Compact - MPC OS 3.11.0 (Live-Listener + Timer Hybrid)
-- Standard Mode, Layer A / Layer B
-- GLOBAL CH = 2 (RX_CHANNEL = 1 in 0-based MPC API), Layer A/B = CH 1 (TX_CHANNEL = 0)
-- Features:
--   * Motorfader 1-8 (Tracks 1-8 in Layer A, Tracks 9-16 in Layer B) + Master Fader 9
--   * Obere Encoder 1-8: Track Pan (inkl. LED-Kranz) + Push-Reset auf Mitte (0.5)
--   * Untere Encoder 9-16: Q-Links 1-8 (Layer A) & Q-Links 9-16 (Layer B)
--   * Track Mute, Solo, RecArm, Track Select + Transport inkl. LED-Feedback
--   * Taste unter Main (Note 48 in Layer A / Note 103 in Layer B): MPC Undo
--   * On-Screen TUI-Feedback auf der MPC bei Layer- und Track-Wechsel
--   * Minimal-invasiver Crash-Fix fuer Projektwechsel in MPC 3.11

local DEVICE_NAME = "xtouchcompact"
local TX_CHANNEL = 0 -- MIDI Channel 1 (0-based, Layer A / Layer B send channel)
local RX_CHANNEL = 1 -- MIDI Channel 2 (0-based, GLOBAL CH 2 in X-Touch Editor)
local OUTPUT_INDEX = 0
local LISTENER_PREFIX = "xtouchcompact_"

local activeLayer = 0 -- 0 = Layer A (Tracks 1-8 / Q-Links 1-8), 1 = Layer B (Tracks 9-16 / Q-Links 9-16)
local touchingFader = {}
local lastSentFader = {}
local lastSentPan = {}
local lastSentLED = {}
local boundCount = -1
local pendingRebind = false
local rebindCooldown = 0

local function clamp7(v)
    if v < 0 then return 0 end
    if v > 127 then return 127 end
    return math.floor(v + 0.5)
end

local function normalizeVolume(rawVal)
    if rawVal == nil then return 0.0 end
    if rawVal > 1.0001 then return rawVal / 100.0 end
    return rawVal
end

local function toMpcVolume(midiVal, currentRawVal)
    local norm = midiVal / 127.0
    if currentRawVal ~= nil and currentRawVal > 1.0001 then return norm * 100.0 end
    return norm
end

local function showFeedback(primary, secondary)
    pcall(function()
        if secondary ~= nil then
            mpc.ui.ShowTUIFeedback(primary, secondary)
        else
            mpc.ui.ShowTUIFeedback(primary)
        end
    end)
end

local function sendCC(cc, value)
    pcall(function()
        xtouchcompact.midiOut.SendMIDICC(RX_CHANNEL, cc, clamp7(value), OUTPUT_INDEX)
    end)
end

local function sendLayerButtonLED(rxNote, layerANote, layerBNote, on)
    local val = on and 127 or 0
    local key = tostring(rxNote) .. "_" .. tostring(layerANote) .. "_" .. tostring(layerBNote)
    if lastSentLED[key] ~= val then
        lastSentLED[key] = val
        pcall(function()
            xtouchcompact.midiOut.SendMIDINoteOn(RX_CHANNEL, rxNote, val, OUTPUT_INDEX)
            if activeLayer == 0 and layerANote ~= nil then
                xtouchcompact.midiOut.SendMIDINoteOn(TX_CHANNEL, layerANote, val, OUTPUT_INDEX)
            elseif activeLayer == 1 and layerBNote ~= nil then
                xtouchcompact.midiOut.SendMIDINoteOn(TX_CHANNEL, layerBNote, val, OUTPUT_INDEX)
            end
        end)
    end
end

local function turnOffAllLEDs()
    for note = 0, 38 do
        pcall(function()
            xtouchcompact.midiOut.SendMIDINoteOn(RX_CHANNEL, note, 0, OUTPUT_INDEX)
        end)
    end
    for note = 16, 54 do
        pcall(function()
            xtouchcompact.midiOut.SendMIDINoteOn(TX_CHANNEL, note, 0, OUTPUT_INDEX)
        end)
    end
    for note = 71, 109 do
        pcall(function()
            xtouchcompact.midiOut.SendMIDINoteOn(TX_CHANNEL, note, 0, OUTPUT_INDEX)
        end)
    end
    lastSentLED = {}
end

local function getNormalTrackCount()
    local ok, val = pcall(function() return mpc.tracks.normalTracks.Count.value end)
    if ok and type(val) == "number" then return val end
    return 0
end

local function getMasterOutputIndex()
    local ok, count = pcall(function() return mpc.tracks.masterTracks.Count.value end)
    if not ok or type(count) ~= "number" then return nil end
    for i = 0, count - 1 do
        local okType, t = pcall(function() return mpc.tracks.masterTracks[i].Type.value end)
        if okType and t == "Output" then return i end
    end
    return nil
end

local function setTrackVolume(index, midiValue)
    if pendingRebind then return end
    if index >= 0 and index < getNormalTrackCount() then
        pcall(function()
            local param = mpc.tracks.normalTracks[index].Volume
            param.value = toMpcVolume(midiValue, param.value)
        end)
    end
end

local function getTrackVolumeNormalized(index)
    if index >= 0 and index < getNormalTrackCount() then
        local ok, val = pcall(function() return mpc.tracks.normalTracks[index].Volume.value end)
        if ok then return normalizeVolume(val) end
    end
    return nil
end

local function setTrackPan(index, midiValue)
    if pendingRebind then return end
    if index >= 0 and index < getNormalTrackCount() then
        pcall(function()
            mpc.tracks.normalTracks[index].Pan.value = midiValue / 127.0
        end)
    end
end

local function resetTrackPan(index)
    if pendingRebind then return end
    if index >= 0 and index < getNormalTrackCount() then
        pcall(function()
            local track = mpc.tracks.normalTracks[index]
            track.Pan.value = 0.5
            showFeedback("Pan Reset: Mitte", track.Name.value)
        end)
    end
end

local function updateSingleFader(faderIdx, rawVolume)
    if pendingRebind then return end
    if faderIdx < 0 or faderIdx > 8 then return end
    if touchingFader[faderIdx] then return end
    local ccVal = clamp7(normalizeVolume(rawVolume) * 127)
    if lastSentFader[faderIdx] ~= ccVal then
        lastSentFader[faderIdx] = ccVal
        sendCC(1 + faderIdx, ccVal)
    end
end

local function updateSingleEncoderRing(encoderIdx, panNorm)
    if pendingRebind then return end
    if encoderIdx < 0 or encoderIdx > 7 then return end
    local ccVal = clamp7((panNorm or 0.5) * 127)
    if lastSentPan[encoderIdx] ~= ccVal then
        lastSentPan[encoderIdx] = ccVal
        sendCC(10 + encoderIdx, ccVal)
        pcall(function()
            local layerCC = (activeLayer == 0) and (10 + encoderIdx) or (37 + encoderIdx)
            xtouchcompact.midiOut.SendMIDICC(TX_CHANNEL, layerCC, ccVal, OUTPUT_INDEX)
        end)
    end
end

local function refreshFaders(force)
    if force then lastSentFader = {} end
    local bankOffset = activeLayer * 8
    for i = 0, 7 do
        if not touchingFader[i] then
            local vNorm = getTrackVolumeNormalized(bankOffset + i)
            local ccVal = vNorm ~= nil and clamp7(vNorm * 127) or 0
            if force or lastSentFader[i] ~= ccVal then
                lastSentFader[i] = ccVal
                sendCC(1 + i, ccVal)
            end
        end
    end

    if not touchingFader[8] then
        local masterIndex = getMasterOutputIndex()
        if masterIndex ~= nil then
            local ok, rawMaster = pcall(function() return mpc.tracks.masterTracks[masterIndex].Volume.value end)
            if ok and rawMaster ~= nil then
                local masterNorm = normalizeVolume(rawMaster)
                local ccVal = clamp7(masterNorm * 127)
                if force or lastSentFader[8] ~= ccVal then
                    lastSentFader[8] = ccVal
                    sendCC(9, ccVal)
                end
            end
        end
    end
end

local function refreshEncoders(force)
    if force then lastSentPan = {} end
    local count = getNormalTrackCount()
    local bankOffset = activeLayer * 8
    for i = 0, 7 do
        local trackIndex = bankOffset + i
        local panVal = 0.5
        if trackIndex < count then
            local ok, p = pcall(function() return mpc.tracks.normalTracks[trackIndex].Pan.value end)
            if ok and p ~= nil then panVal = p end
        end
        updateSingleEncoderRing(i, panVal)
    end
end

local function refreshTrackLEDs(force)
    if force then lastSentLED = {} end
    local count = getNormalTrackCount()
    local current = -1
    pcall(function() current = mpc.tracks.currentTrack.Index.value end)
    local bankOffset = activeLayer * 8

    for i = 0, 7 do
        local trackIndex = bankOffset + i
        local muteOn, soloOn, armOn = false, false, false
        if trackIndex < count then
            pcall(function()
                local t = mpc.tracks.normalTracks[trackIndex]
                muteOn = t.Mute.value
                soloOn = t.Solo.value
                armOn = t.RecArm.value
            end)
        end
        sendLayerButtonLED(i,      16 + i, 71 + i, muteOn)
        sendLayerButtonLED(8 + i,  24 + i, 79 + i, soloOn)
        sendLayerButtonLED(16 + i, 32 + i, 87 + i, armOn)
        sendLayerButtonLED(24 + i, 40 + i, 95 + i, current == trackIndex)
    end
end

local function refreshTransportLEDs()
    local isPlaying, isRecording, isLooping = false, false, false
    pcall(function()
        isPlaying = mpc.sequencer.Playing.value
        isRecording = (mpc.sequencer.RecordState.value ~= 0)
        isLooping = mpc.sequencer.Loop.value
    end)

    sendLayerButtonLED(35, 51, 106, isLooping)
    sendLayerButtonLED(36, 52, 107, isRecording)
    sendLayerButtonLED(37, 53, 108, not isPlaying)
    sendLayerButtonLED(38, 54, 109, isPlaying)

    local canUndo = false
    pcall(function() canUndo = mpc.commandManager.CanUndo() end)
    sendLayerButtonLED(32, 48, 103, canUndo)
end

local function unbindAllListeners()
    local maxIdx = boundCount - 1
    if maxIdx > 127 then maxIdx = 127 end
    for i = 0, maxIdx do
        local baseId = LISTENER_PREFIX .. tostring(i)
        pcall(function()
            local track = mpc.tracks.normalTracks[i]
            track.Volume:stopListening(baseId .. "_vol")
            track.Pan:stopListening(baseId .. "_pan")
            track.Mute:stopListening(baseId .. "_mute")
            track.Solo:stopListening(baseId .. "_solo")
            track.RecArm:stopListening(baseId .. "_recarm")
        end)
    end

    pcall(function()
        local masterIndex = getMasterOutputIndex()
        if masterIndex ~= nil then
            mpc.tracks.masterTracks[masterIndex].Volume:stopListening(LISTENER_PREFIX .. "master_vol")
        end
        mpc.tracks.masterTracks[0].Volume:stopListening(LISTENER_PREFIX .. "master_vol")
    end)

    pcall(function()
        mpc.tracks.normalTracks.Count:stopListening(LISTENER_PREFIX .. "track_count")
        mpc.tracks.currentTrack.Index:stopListening(LISTENER_PREFIX .. "cur_track")
        mpc.sequencer.Playing:stopListening(LISTENER_PREFIX .. "play")
        mpc.sequencer.RecordState:stopListening(LISTENER_PREFIX .. "rec")
        mpc.sequencer.Loop:stopListening(LISTENER_PREFIX .. "loop")
    end)
end

local function bindAllListeners()
    unbindAllListeners()

    local count = getNormalTrackCount()
    boundCount = count

    for i = 0, count - 1 do
        local idx = i
        pcall(function()
            local track = mpc.tracks.normalTracks[idx]
            local baseId = LISTENER_PREFIX .. tostring(idx)

            track.Volume:listen(function(val)
                if pendingRebind or idx >= getNormalTrackCount() then return end
                local col = idx - (activeLayer * 8)
                if col >= 0 and col < 8 then
                    updateSingleFader(col, val)
                end
            end, baseId .. "_vol")

            track.Pan:listen(function(val)
                if pendingRebind or idx >= getNormalTrackCount() then return end
                local col = idx - (activeLayer * 8)
                if col >= 0 and col < 8 then
                    updateSingleEncoderRing(col, val)
                end
            end, baseId .. "_pan")

            track.Mute:listen(function(val)
                if pendingRebind or idx >= getNormalTrackCount() then return end
                local col = idx - (activeLayer * 8)
                if col >= 0 and col < 8 then
                    sendLayerButtonLED(col, 16 + col, 71 + col, val)
                end
            end, baseId .. "_mute")

            track.Solo:listen(function(val)
                if pendingRebind or idx >= getNormalTrackCount() then return end
                local col = idx - (activeLayer * 8)
                if col >= 0 and col < 8 then
                    sendLayerButtonLED(8 + col, 24 + col, 79 + col, val)
                end
            end, baseId .. "_solo")

            track.RecArm:listen(function(val)
                if pendingRebind or idx >= getNormalTrackCount() then return end
                local col = idx - (activeLayer * 8)
                if col >= 0 and col < 8 then
                    sendLayerButtonLED(16 + col, 32 + col, 87 + col, val)
                end
            end, baseId .. "_recarm")
        end)
    end

    pcall(function()
        local masterIndex = getMasterOutputIndex()
        if masterIndex ~= nil then
            mpc.tracks.masterTracks[masterIndex].Volume:listen(function(val)
                if not pendingRebind then
                    updateSingleFader(8, val)
                end
            end, LISTENER_PREFIX .. "master_vol")
        end
    end)

    pcall(function()
        mpc.tracks.normalTracks.Count:listen(function(_)
            pendingRebind = true
            rebindCooldown = 3
        end, LISTENER_PREFIX .. "track_count")

        mpc.tracks.currentTrack.Index:listen(function(_)
            if not pendingRebind then
                refreshTrackLEDs(true)
            end
        end, LISTENER_PREFIX .. "cur_track")

        mpc.sequencer.Playing:listen(function(_)
            refreshTransportLEDs()
        end, LISTENER_PREFIX .. "play")

        mpc.sequencer.RecordState:listen(function(_)
            refreshTransportLEDs()
        end, LISTENER_PREFIX .. "rec")

        mpc.sequencer.Loop:listen(function(_)
            refreshTransportLEDs()
        end, LISTENER_PREFIX .. "loop")
    end)
end

local function switchLayer(newLayer)
    if activeLayer == newLayer then return end
    activeLayer = newLayer
    if not pendingRebind then
        refreshFaders(true)
        refreshEncoders(true)
        refreshTrackLEDs(true)
        refreshTransportLEDs()
    end
    if activeLayer == 0 then
        showFeedback("X-Touch: Layer A", "Tracks 1-8 | Q-Links 1-8")
    else
        showFeedback("X-Touch: Layer B", "Tracks 9-16 | Q-Links 9-16")
    end
end

local function registerNote(note)
    xtouchcompact.mappings.script.AddNoteToScript(TX_CHANNEL, note)
end

local function unregisterNote(note)
    xtouchcompact.mappings.script.RemoveNoteToScript(TX_CHANNEL, note)
end

local function registerCC(cc)
    xtouchcompact.mappings.script.AddCCToScript(TX_CHANNEL, cc)
end

local function unregisterCC(cc)
    xtouchcompact.mappings.script.RemoveCCToScript(TX_CHANNEL, cc)
end

local function toggleTrackProperty(trackIndex, propertyName)
    if pendingRebind then return end
    if trackIndex < 0 or trackIndex >= getNormalTrackCount() then return end
    pcall(function()
        local property = mpc.tracks.normalTracks[trackIndex][propertyName]
        property.value = not property.value
    end)
end

local function selectTrack(trackIndex)
    if pendingRebind then return end
    if trackIndex < 0 or trackIndex >= getNormalTrackCount() then return end
    pcall(function()
        local trackName = mpc.tracks.normalTracks[trackIndex].Name.value
        mpc.tracks.SetCurrentTrack(trackName)
        refreshTrackLEDs(true)
        showFeedback("Track " .. tostring(trackIndex + 1), trackName)
    end)
end

local function handleUndo()
    pcall(function()
        if mpc.commandManager.CanUndo() then
            mpc.commandManager.Undo()
            showFeedback("X-Touch: Undo", "Schritt rueckgaengig gemacht")
        else
            showFeedback("X-Touch: Undo", "Nichts zum Rueckgaengigmachen")
        end
    end)
end

local function handleTransport(note)
    pcall(function()
        if note == 48 or note == 103 then
            handleUndo()
        elseif note == 49 or note == 104 then
            mpc.sequencer.StepBack()
        elseif note == 50 or note == 105 then
            mpc.sequencer.StepForward()
        elseif note == 51 or note == 106 then
            mpc.sequencer.Loop.value = not mpc.sequencer.Loop.value
        elseif note == 52 or note == 107 then
            mpc.sequencer.Record()
        elseif note == 53 or note == 108 then
            mpc.sequencer.Stop()
        elseif note == 54 or note == 109 then
            mpc.sequencer.TogglePlay()
        end
    end)
end

--------------------------- REQUIRED FUNCTIONS -------------------------
---------------------------- Called from MPC ---------------------------

function xtouchcompact.HandleMIDINoteOn(channel, note, velocity)
    if channel ~= TX_CHANNEL or velocity == 0 then return end

    if note >= 0 and note <= 47 then
        switchLayer(0)
    elseif note >= 55 and note <= 102 then
        switchLayer(1)
    end

    if note >= 0 and note <= 7 then
        resetTrackPan(note)
    elseif note >= 55 and note <= 62 then
        resetTrackPan((note - 55) + 8)
    elseif note >= 16 and note <= 23 then
        toggleTrackProperty(note - 16, "Mute")
    elseif note >= 24 and note <= 31 then
        toggleTrackProperty(note - 24, "Solo")
    elseif note >= 32 and note <= 39 then
        toggleTrackProperty(note - 32, "RecArm")
    elseif note >= 40 and note <= 47 then
        selectTrack(note - 40)
    elseif note >= 71 and note <= 78 then
        toggleTrackProperty(note - 71 + 8, "Mute")
    elseif note >= 79 and note <= 86 then
        toggleTrackProperty(note - 79 + 8, "Solo")
    elseif note >= 87 and note <= 94 then
        toggleTrackProperty(note - 87 + 8, "RecArm")
    elseif note >= 95 and note <= 102 then
        selectTrack(note - 95 + 8)
    else
        handleTransport(note)
    end

    if not pendingRebind then
        refreshTrackLEDs(false)
        refreshTransportLEDs()
    end
end

function xtouchcompact.HandleMIDINoteOff(channel, note, velocity)
    if channel ~= TX_CHANNEL then return end
    if not pendingRebind then
        refreshTrackLEDs(true)
        refreshTransportLEDs()
    end
end

function xtouchcompact.HandleMIDICC(channel, cc, value)
    if channel ~= TX_CHANNEL then return end

    if cc >= 101 and cc <= 109 then
        touchingFader[cc - 101] = (value >= 64)
        return
    elseif cc >= 110 and cc <= 118 then
        touchingFader[cc - 110] = (value >= 64)
        return
    end

    if cc >= 1 and cc <= 8 then
        switchLayer(0)
        local idx = cc - 1
        lastSentFader[idx] = value
        setTrackVolume(idx, value)
    elseif cc == 9 then
        if pendingRebind then return end
        lastSentFader[8] = value
        local masterIndex = getMasterOutputIndex()
        if masterIndex ~= nil then
            pcall(function()
                local param = mpc.tracks.masterTracks[masterIndex].Volume
                param.value = toMpcVolume(value, param.value)
            end)
        end
    elseif cc >= 10 and cc <= 17 then
        switchLayer(0)
        local idx = cc - 10
        lastSentPan[idx] = value
        setTrackPan(idx, value)
    elseif cc >= 28 and cc <= 35 then
        switchLayer(1)
        local idx = cc - 28
        lastSentFader[idx] = value
        setTrackVolume(8 + idx, value)
    elseif cc == 36 then
        if pendingRebind then return end
        lastSentFader[8] = value
        local masterIndex = getMasterOutputIndex()
        if masterIndex ~= nil then
            pcall(function()
                local param = mpc.tracks.masterTracks[masterIndex].Volume
                param.value = toMpcVolume(value, param.value)
            end)
        end
    elseif cc >= 37 and cc <= 44 then
        switchLayer(1)
        local idx = cc - 37
        lastSentPan[idx] = value
        setTrackPan(8 + idx, value)
    end
end

function xtouchcompact.HandleMIDISysex(sysexChars)
end

function xtouchcompact.HandleTimer()
    local count = getNormalTrackCount()

    if count ~= boundCount and not pendingRebind then
        pendingRebind = true
        rebindCooldown = 3
        return
    end

    if pendingRebind then
        if rebindCooldown > 0 then
            rebindCooldown = rebindCooldown - 1
            return
        end
        if count > 0 then
            pendingRebind = false
            touchingFader = {}
            bindAllListeners()
            refreshFaders(true)
            refreshEncoders(true)
            refreshTrackLEDs(true)
            refreshTransportLEDs()
        end
    end
end

function xtouchcompact.OnLoad()
    activeLayer = 0
    touchingFader = {}
    lastSentFader = {}
    lastSentPan = {}
    lastSentLED = {}
    boundCount = -1
    pendingRebind = false
    rebindCooldown = 0

    for cc = 1, 17 do registerCC(cc) end
    for cc = 28, 44 do registerCC(cc) end
    for cc = 101, 118 do registerCC(cc) end
    for note = 0, 109 do registerNote(note) end

    for i = 0, 7 do
        xtouchcompact.mappings.controlSurface.qlinks.AddAbsoluteCCToQLink(TX_CHANNEL, 18 + i, i)
        xtouchcompact.mappings.controlSurface.qlinks.AddAbsoluteCCToQLink(TX_CHANNEL, 45 + i, 8 + i)
    end

    bindAllListeners()
    refreshFaders(true)
    refreshEncoders(true)
    refreshTrackLEDs(true)
    refreshTransportLEDs()

    xtouchcompact.timer.Start(500)
    showFeedback("X-Touch Compact verbunden", "Layer A: Tracks 1-8 | Q-Links 1-8")
end

function xtouchcompact.OnUnload()
    xtouchcompact.timer.Stop()
    unbindAllListeners()
    turnOffAllLEDs()

    for cc = 1, 17 do unregisterCC(cc) end
    for cc = 28, 44 do unregisterCC(cc) end
    for cc = 101, 118 do unregisterCC(cc) end
    for note = 0, 109 do unregisterNote(note) end

    for i = 0, 7 do
        xtouchcompact.mappings.controlSurface.qlinks.RemoveAbsoluteCCToQLink(TX_CHANNEL, 18 + i)
        xtouchcompact.mappings.controlSurface.qlinks.RemoveAbsoluteCCToQLink(TX_CHANNEL, 45 + i)
    end
end
