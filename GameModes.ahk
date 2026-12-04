; Game modes chosen in the lobby picker ("Where do you want to Play?"). One
; profile per mode; the rest of the macro asks the profile, never the mode name.
;   picker   - learned button for the mode's picker card
;   approach - Solo route from the picker to Play Here / Find Match:
;              "panel":  hold W until the matchmaking panel opens (Summer)
;              "npc":    hold W until the [E] Flutter prompt, press E, click
;                        [View Event Tower], then the tower panel's Start (Misty)
;   queueApproach - the same in Queue mode:
;              "stages": hold D until the "Misty Village Stages" popup, pick
;                        Night Stages while open (else Day), then Select (Misty)
;   route    - read the minimap route and walk to a checkpoint before placing
;   cards    - the mode shows card choices during a match
;   queue    - Queue mode (Find Match) is offered; otherwise Solo is forced
;   palette  - lit-path colours for the vision ("pathpalette"): "lime", or
;              "misty" (white chevrons into magenta ones; placement starts at
;              the white/magenta junction)
;   layouts  - saved placement spots (placement_layouts.ini and the learned
;              placement profile) are used; off where the spawn shifts a little
;              every match, so units are placed from what is on screen only
global GAME_MODES := [
    {name:"Summer",picker:"PickerSummer",approach:"panel",queueApproach:"panel",route:true,cards:true,queue:true,palette:"lime",layouts:true},
    {name:"Misty Village",picker:"PickerMisty",approach:"npc",queueApproach:"stages",route:false,cards:false,queue:true,palette:"misty",layouts:false}]
global gGameMode := GAME_MODES[1],gGameModeControl := 0
; Picker: how long to wait for it after a Play click, and card attempts per round.
global LOBBY_PICKER_WAIT_MS := 4000,LOBBY_PICKER_ATTEMPT_LIMIT := 3
; Event NPC: W walking time cap per round, the W tap length between prompt
; reads, and the share of the learned walk time held in one go before tapping.
global LOBBY_NPC_WALK_MS := 12000,LOBBY_NPC_PULSE_MS := 250,LOBBY_NPC_LEARNED_SHARE := 0.7
global LOBBY_DIALOGUE_WAIT_MS := 4000,LOBBY_TALK_ATTEMPT_LIMIT := 3,LOBBY_TOWER_ATTEMPT_LIMIT := 3
; Event stages (Misty Queue): D hold until the popup, attempts per stage, and
; the least time left before dawn for which Night Stages is still chosen.
global LOBBY_STAGES_WALK_MS := 12000,LOBBY_STAGES_POLL_MS := 150,LOBBY_STAGE_ATTEMPT_LIMIT := 3
global NIGHT_STAGE_MIN_LEFT_S := 180

GameModeNames() {
    names := []
    for mode in GAME_MODES
        names.Push(mode.name)
    return names
}

GameModeByName(name) {
    for mode in GAME_MODES {
        if mode.name=name
            return mode
    }
    return GAME_MODES[1]
}

; The session's profile, read at every run start (PrepareRunStart).
ReadGameMode() {
    global gGameModeControl,gGameMode
    gGameMode := GameModeByName(gGameModeControl?gGameModeControl.Text:"Summer")
    return gGameMode
}

GameModeApproach() => gQueueMode ? gGameMode.queueApproach : gGameMode.approach
GameModeWalksRoute() => gGameMode.route

; GUI: the dropdown beside Solo/Queue; the choice is saved with the unit settings.
AddGameModeControl(app,options) {
    global gGameModeControl,gGameMode,UNIT_SETTINGS_FILE
    gGameMode := GameModeByName(IniRead(UNIT_SETTINGS_FILE,"Macro","game_mode","Summer"))
    names := GameModeNames(),index := 1
    for i,name in names {
        if name=gGameMode.name
            index := i
    }
    gGameModeControl := app.AddDropDownList(options " Choose" index,names)
    gGameModeControl.OnEvent("Change",GameModeChanged)
    return gGameModeControl
}

GameModeChanged(control,*) {
    global UNIT_SETTINGS_FILE
    try IniWrite control.Text,UNIT_SETTINGS_FILE,"Macro","game_mode"
    ApplyGameModeLock()
}

; A mode without Queue holds Solo/Queue on Solo; switching back restores the
; saved choice.
ApplyGameModeLock() {
    global gGameModeControl,gMatchMode,UNIT_SETTINGS_FILE
    if !gGameModeControl || !gMatchMode
        return
    if GameModeByName(gGameModeControl.Text).queue {
        gMatchMode.Enabled := true
        gMatchMode.Choose(IniRead(UNIT_SETTINGS_FILE,"Macro","mode","Solo")="Queue"?2:1)
    } else {
        gMatchMode.Choose(1)
        gMatchMode.Enabled := false
    }
}

; -----------------------------------------------------------------------------
; Lobby: picker and event NPC (screens read by OCR: their layout shifts with
; the window shape, their words do not)
; -----------------------------------------------------------------------------

HasModePicker() {
    global gRunning
    if !gRunning
        return false
    for row in ReadOcrRows(180,210,620,270) {
        if RegExMatch(NormalizeWords(row.text),"where\s*do\s*you|want\s*to\s*play")
            return true
    }
    return false
}

; The card click is confirmed by the picker closing.
ClickModePickerCard() {
    global gGameMode,LOBBY_PANEL_POLL_MS
    Log("Lobby picker: choose " gGameMode.name ".")
    return ClickButton(gGameMode.picker,-1,() => WaitFor(() => !HasModePicker(),2000,LOBBY_PANEL_POLL_MS))
}

; The NPC's "[E] Flutter" interact prompt (the speech bubble beside it has no
; text to read). OCR can drop the F.
HasNpcPrompt() {
    global gRunning
    if !gRunning
        return false
    for row in ReadOcrRows(330,170,720,420) {
        if RegExMatch(NormalizeWords(row.text),"f?lutter")
            return true
    }
    return false
}

; Walk W to the NPC and stop as soon as its prompt shows. A prompt read (OCR)
; takes long enough that reading during one long W hold walked well past the
; NPC, so W is tapped (LOBBY_NPC_PULSE_MS) with a read after each tap: the
; overshoot is at most one tap. The walk time that reached the prompt is
; learned (learning.ini [lobby.npc]); next time most of it is walked in one
; hold before tapping, so only the last stretch is slow.
WalkToNpcPrompt() {
    global gRunning,LEARNING_FILE,LOBBY_NPC_WALK_MS,LOBBY_NPC_PULSE_MS,LOBBY_NPC_LEARNED_SHARE
    if HasNpcPrompt()
        return true
    learned := MemoryRead("lobby.npc","walk_ms","0")
    walked := 0
    if IsInteger(learned) && learned>0 {
        lead := Min(LOBBY_NPC_WALK_MS,Round(learned*LOBBY_NPC_LEARNED_SHARE))
        Log("Hold W " lead " ms (learned walk to the NPC: " learned " ms), then tap W until the prompt shows.")
        if !HoldWalkKey(lead)
            return false
        walked := lead
    } else
        Log("Tap W until the [E] Flutter prompt shows (walk time not learned yet).")
    while gRunning {
        if HasNpcPrompt() {
            try IniWrite walked,LEARNING_FILE,"lobby.npc","walk_ms"
            Log("[E] Flutter prompt seen after " walked " ms of walking; W released.")
            return true
        }
        if walked>=LOBBY_NPC_WALK_MS || !HoldWalkKey(LOBBY_NPC_PULSE_MS)
            return false
        walked += LOBBY_NPC_PULSE_MS
    }
    return false
}

HoldWalkKey(ms) {
    Send "{w down}"
    try return ActionPause(ms,false)
    finally Send "{w up}"
}

; The NPC dialogue's choice row: [View Event Tower] / How does the tower work? / [Leave].
HasEventTowerDialogue() {
    global gRunning
    if !gRunning
        return false
    for row in ReadOcrRows(ButtonRegion("EventTowerView")*) {
        if RegExMatch(NormalizeWords(row.text),"event\s*tower|tower\s*work|\bleave\b")
            return true
    }
    return false
}

; The tower panel's green Start under the floor list.
HasTowerStart() {
    global gRunning
    if !gRunning || CountRef(330,425,470,470,4,IsUiGreen)<8
        return false
    for row in ReadOcrRows(ButtonRegion("TowerStart")*) {
        if NormalizeWords(row.text)="start"
            return true
    }
    return false
}

; -----------------------------------------------------------------------------
; Lobby: event stages (Misty Village, Queue)
; -----------------------------------------------------------------------------

; The "Misty Village Stages" popup (Day Stages / Night Stages cards).
HasStagesPopup() {
    global gRunning
    if !gRunning
        return false
    for row in ReadOcrRows(200,205,600,270) {
        if RegExMatch(NormalizeWords(row.text),"village\s*stages|^stages$")
            return true
    }
    return false
}

; Night Stages while it is open with at least NIGHT_STAGE_MIN_LEFT_S left
; ("Dawn breaks in 47:35"); otherwise, or when unreadable, Day Stages.
; "Night falls in 23:43" means night is still closed.
ChooseEventStage() {
    global NIGHT_STAGE_MIN_LEFT_S
    text := ""
    for row in ReadOcrRows(400,275,520,340)
        text .= " " NormalizeWords(row.text)
    stage := StageFromNightCard(text)
    Log("Event stages: night card reads '" Trim(text) "' -> " stage " Stages.")
    return stage
}

StageFromNightCard(text) {
    global NIGHT_STAGE_MIN_LEFT_S
    if !RegExMatch(text,"dawn\s*break")
        return "Day"
    ; NormalizeWords turns "47:35" into "47 35".
    if !RegExMatch(text,"(\d{1,2})[\s:.]+(\d{2})\b",&time)
        return "Day"
    return Integer(time[1])*60+Integer(time[2])>=NIGHT_STAGE_MIN_LEFT_S ? "Night" : "Day"
}

; The stage panel's green Select (left of "Friends Only").
HasStageSelect() {
    global gRunning
    if !gRunning || CountRef(345,422,455,462,4,IsUiGreen)<8
        return false
    for row in ReadOcrRows(ButtonRegion("StageSelect")*) {
        if NormalizeWords(row.text)="select"
            return true
    }
    return false
}

; Hold D until the stages popup shows (like Summer's W walk to its panel).
WalkToStagesPopup() {
    global LOBBY_STAGES_WALK_MS,LOBBY_STAGES_POLL_MS
    if HasStagesPopup()
        return true
    Log("Hold D until the Misty Village Stages popup appears, then release D.")
    shown := false
    Send "{d down}"
    try shown := WaitFor(HasStagesPopup,LOBBY_STAGES_WALK_MS,LOBBY_STAGES_POLL_MS)
    finally Send "{d up}"
    return shown
}

; -----------------------------------------------------------------------------
; Placement: modes without saved spots, and the Misty junction fallback
; -----------------------------------------------------------------------------

GameModeUsesLayouts() {
    global gGameMode
    return !IsSet(gGameMode) || !IsObject(gGameMode) || gGameMode.layouts
}

; Misty Village: the junction's spots are used up or keep failing (another
; player's units in multiplayer): from now on place along any lit path in
; view, nearest the player first. Once per match ("worldreset" restores it).
ReleasePlacementJunction(reason) {
    global gMapModel
    if !gMapModel || !gMapModel.HasProp("stationary") || !gMapModel.stationary
        || (gMapModel.HasProp("junctionReleased") && gMapModel.junctionReleased)
        return false
    gMapModel.junctionReleased := true
    VisionRequest("pathanchor off")
    RefreshPlacementSearch()
    Log("Misty Village: " reason "; placing along any lit path in view from now on.")
    return true
}

; One verified key press in Roblox (E to talk to the NPC).
PressGameKey(key) {
    global gRunning
    hwnd := FindRoblox()
    if !gRunning || !hwnd
        return false
    WinActivate "ahk_id " hwnd
    if !WinWaitActive("ahk_id " hwnd,,2) || !BeginInputAction()
        return false
    SendEvent "{" key " down}"
    try return ActionPause(120,false)
    finally {
        SendEvent "{" key " up}"
        EndInputAction()
        Log("Pressed " StrUpper(key) ".")
    }
}

; -----------------------------------------------------------------------------
; Match preparation for modes without a route
; -----------------------------------------------------------------------------

; Misty Village starts every match on the same spot beside the path: no route,
; no walking. Camera first (I tilt, O zoom), then P. The minimap is still read
; when it can be, only so learned layouts and the lit-path memory have a map
; id; nothing here depends on it.
PrepareStationarySpot() {
    global gMapModel,gCameraOverheadReady,gGameMode
    CloseUnitManagerIfOpen("Unit manager left open from the last match; press F once to close it before placement.")
    gCameraOverheadReady := false
    VisionRequest("worldreset")
    VisionRequest("pathpalette " gGameMode.palette)
    model := VisionMapModel()
    if !model {
        frame := CaptureMiniMap()
        if frame && frame.valid
            model := ReadMapModel(frame)
    }
    gMapModel := StationaryMapModel(model)
    BeginTimedPreparation()
    if !CameraReset()
        return false
    if !EnsurePathLight("vote")
        return false
    Log(gGameMode.name ": fixed starting spot; no route walking. Placement stays in this view.")
    return true
}

; Checkpoint 3 of 3 is the final area: after repeated failures placement
; refreshes its local attempts (RetryFinalCheckpointPlacement) and never walks.
StationaryMapModel(model) {
    if !model
        model := {id:"",source:"none",player:0,baseMarker:0,nodes:Map()}
    model.checkpoints := [],model.checkpointIndex := 3,model.stationary := true
    return model
}
