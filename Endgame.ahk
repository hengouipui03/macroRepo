; [Reward popups] -> Result modal -> Next -> exit row -> wait for a fresh Vote Start.
; The Village Shop popup (Misty Village) can cover the result modal or the
; exit row; it is closed first: the unit manager (which can hide the shop's
; X), then its X, then "LEAVE THE SHOP?" -> Leave. The shop sits on top of
; everything, so it is read before the other end screens (an exit row read
; first once cancelled the X click on its pre-click recheck).
; The exit row is Return to lobby (left) and one button on its right whose word
; changes with the outcome and mode (Replay, Retry, Next) but always leads to
; the next Vote Start; it is found by position, not by its word. Stage name
; "replay" covers that right-hand button.
global gEndHandling := false,gAwaitingReplayMap := false,gAwaitingLobby := false,gEndResult := ""
global gEndNextClickAt := 0,gEndScreenAt := 0,gEndScreenCache := 0
global gEndRewardOcrQuietUntil := 0,gEndShopOcrQuietUntil := 0
; Reference-space band read for the Village Shop title and its "LEAVE THE
; SHOP?" confirmation (word boxes: Leave and Stay share one line), the shop's
; X when no red control can be found there (it may be under the unit manager
; until F closes it), and the confirmation's Leave when its word is unread.
global END_SHOP_BAND := [250,190,560,365],END_SHOP_CLOSE := {x:525,y:218},END_SHOP_LEAVE := {x:329,y:343}
; Reference-space band of the reward popup's "(Click anywhere to continue)".
global END_REWARD_CAPTION := {x1:320,y1:498,x2:480,y2:518}

ResetEndGameFlow() {
    global gEndHandling,gAwaitingReplayMap,gAwaitingLobby,gEndResult,gEndNextClickAt,gEndScreenAt,gEndScreenCache,gEndRewardOcrQuietUntil,gEndShopOcrQuietUntil
    gEndHandling := false,gAwaitingReplayMap := false,gAwaitingLobby := false,gEndResult := ""
    gEndNextClickAt := 0,gEndScreenAt := 0,gEndScreenCache := 0
    gEndRewardOcrQuietUntil := 0,gEndShopOcrQuietUntil := 0
}

EndEmptyScreen() => {stage:"none",result:"",x:0,y:0}

EndScreenColours(frame) {
    if !frame.valid
        return "none"
    nextGreen := UnitPanelColourHits(frame,250,365,400,435,IsUiGreen)
    covered := false
    if nextGreen>=12 {
        dark := 0
        for x in [150,220,300,400,470] {
            for y in [240,280,310,340] {
                RGB(frame.AtRef(x,y),&r,&g,&b)
                dark += Max(r,g,b)<70?1:0
            }
        }
        if dark>=14
            return "next"
        ; Next is there but something lit sits over the dark result modal:
        ; the Village Shop (confirmed by its title before anything is clicked).
        covered := true
    }
    if UnitPanelColourHits(frame,240,95,400,150,IsUiGreen)>=12
        && UnitPanelColourHits(frame,400,95,565,150,IsUiYellow)>=12
        return "replay"
    if EndRewardCaptionLikely(frame)
        return "reward"
    return covered?"covered":"none"
}

; Word boxes of END_SHOP_BAND: the confirmation ("leave the shop", with the
; Leave button = the lowest "leave" word in the left half) wins over the shop
; title ("village shop"), which stays visible behind it.
ParseVillageShopWords(words,geometry) {
    global END_SHOP_CLOSE,END_SHOP_LEAVE
    list := []
    for word in words
        list.Push({text:NormalizeWords(word.text),x:(word.x+word.w/2)*800/geometry.cw,y:(word.y+word.h/2)*600/geometry.ch})
    confirm := false,title := false,leave := 0
    for index,word in list {
        next := index<list.Length?list[index+1].text:""
        after := index+1<list.Length?list[index+2].text:""
        if word.text="leave" && next="the" && RegExMatch(after,"^shop")
            confirm := true
        if word.text="village" && RegExMatch(next,"^shop")
            title := true
        if word.text="leave" && word.x<400 && (!leave || word.y>leave.y)
            leave := word
    }
    if confirm {
        point := leave && leave.y>=END_SHOP_LEAVE.y-30 ? leave : END_SHOP_LEAVE
        return {stage:"shopleave",result:"",x:point.x,y:point.y}
    }
    if title
        return {stage:"shop",result:"",x:END_SHOP_CLOSE.x,y:END_SHOP_CLOSE.y}
    return EndEmptyScreen()
}

; Close the unit manager first (one F, only after two readings confirm it is
; open: it can hide the shop's X), then click the shop's red X, found again
; now that nothing covers it.
CloseVillageShop(screen) {
    CloseUnitManagerIfOpen("Village Shop over the end screen; press F once to close the unit manager first.")
    point := {stage:"shop",x:screen.x,y:screen.y}
    frame := RefPixels(480,180,570,255)
    if frame.valid && FindCompactRedControl(frame,&nx,&ny) && (geometry := WindowGeometry())
        point.x := nx*800/geometry.cw,point.y := ny*600/geometry.ch
    return ClickEndGameButton(point)
}

; End-game reward popups (Sky Portal, secret portal, ...) come before the
; result screen and always carry the caption "(Click anywhere to continue)"
; under the item name. Cheap gate: white text with a dark outline in that
; caption band: 4-4.6% of samples on a real popup, ~2% when the unit hotbar's
; "Lv." labels sit there, under 0.5% in other gameplay. OCR of the caption
; confirms it before anything is clicked.
IsCaptionWhite(color) {
    RGB(color,&r,&g,&b)
    return Min(r,g,b)>=215
}

IsCaptionOutline(color) {
    RGB(color,&r,&g,&b)
    return Max(r,g,b)<=70
}

EndRewardCaptionLikely(frame) {
    global END_REWARD_CAPTION
    band := END_REWARD_CAPTION
    ; Sample real pixels (step 2): the caption strokes are thinner than the
    ; 4-unit reference grid used by the other end-screen colour checks.
    x1 := Max(2,Round(band.x1*frame.scaleX)-frame.left),x2 := Min(frame.width-3,Round(band.x2*frame.scaleX)-frame.left)
    y1 := Max(2,Round(band.y1*frame.scaleY)-frame.top),y2 := Min(frame.height-3,Round(band.y2*frame.scaleY)-frame.top)
    total := 0,outlined := 0,y := y1
    while y<=y2 {
        x := x1
        while x<=x2 {
            total += 1
            if IsCaptionWhite(frame.At(x,y))
                && (IsCaptionOutline(frame.At(x-2,y)) || IsCaptionOutline(frame.At(x+2,y))
                || IsCaptionOutline(frame.At(x,y-2)) || IsCaptionOutline(frame.At(x,y+2)))
                outlined += 1
            x += 2
        }
        y += 2
    }
    return total && outlined/total>=0.03
}

ParseEndRewardRows(rows) {
    ; Any spot dismisses the popup; this one is clear of the HUD buttons,
    ; side popups and (later) the result modal's Next.
    for row in rows {
        if RegExMatch(NormalizeWords(row.text),"click\s*anywhere|to\s*continue")
            return {stage:"reward",result:"",x:400,y:460}
    }
    return EndEmptyScreen()
}

; rightButton: the colours already show a button right of Return to lobby, so
; an unread word there still yields its position (mirrored around the centre).
ParseEndScreenRows(rows,geometry,rightButton := false) {
    outcome := "",stats := false,next := 0,lobby := 0,right := []
    for row in rows {
        text := NormalizeWords(row.text)
        x := (row.x+row.w/2)*800/geometry.cw
        y := (row.y+row.h/2)*600/geometry.ch
        if x>=100 && x<=540 && y>=130 && y<=230 {
            if RegExMatch(text,"\bvictory[il1]*\b")
                outcome := "victory"
            else if RegExMatch(text,"\bdefeat\b")
                outcome := "defeat"
        }
        if x>=100 && x<=540 && y>=230 && y<=350
            && RegExMatch(text,"total\s*time|waves\s*completed")
            stats := true
        if RegExMatch(text,"\bnext\b") && x>=240 && x<=420 && y>=345 && y<=450
            next := {x:x,y:y}
        if RegExMatch(text,"\breturn\s*to\s*lobby\b") && x>=200 && x<=410 && y>=75 && y<=175
            lobby := {x:x,y:y}
        else if RegExMatch(text,"[a-z]{2}") && !RegExMatch(text,"lobby|waiting|players") && x>=385 && x<=610 && y>=75 && y<=175
            right.Push({x:x,y:y})
    }
    if next
        return {stage:"next",result:outcome,x:next.x,y:next.y}
    if !lobby
        return EndEmptyScreen()
    ; Any word on the lobby button's row, right of it: Replay, Retry or Next.
    best := 0
    for row in right {
        if row.x>lobby.x+40 && Abs(row.y-lobby.y)<25 && (!best || Abs(row.y-lobby.y)<Abs(best.y-lobby.y))
            best := row
    }
    if !best && rightButton
        best := {x:800-lobby.x,y:lobby.y}
    if best
        return {stage:"replay",result:"",x:best.x,y:best.y,lobby:lobby}
    return EndEmptyScreen()
}

ReadEndScreen(force := false) {
    global gEndScreenAt,gEndScreenCache,gEndRewardOcrQuietUntil,gEndHandling,gEndShopOcrQuietUntil,END_SHOP_BAND
    if !force && gEndScreenCache && A_TickCount-gEndScreenAt<300
        return gEndScreenCache
    geometry := WindowGeometry(),screen := EndEmptyScreen()
    if geometry {
        kind := EndScreenColours(RefPixels(100,60,780,522))
        ; The Village Shop first: it covers whatever end screen is under it.
        ; Read only once an end screen shows (never during normal play).
        if (kind!="none" || gEndHandling) && (force || A_TickCount>=gEndShopOcrQuietUntil) {
            screen := ParseVillageShopWords(ReadOcrRows(END_SHOP_BAND[1],END_SHOP_BAND[2],END_SHOP_BAND[3],END_SHOP_BAND[4],true),geometry)
            if screen.stage="none"
                gEndShopOcrQuietUntil := A_TickCount+3000
        }
        if screen.stage="none" && kind="next"
            screen := ParseEndScreenRows(ReadOcrRows(250,365,400,435),geometry)
        if screen.stage="none" && (kind="replay" || gEndHandling) {
            ; Focused crops are important: full-screen OCR can miss Replay.
            ; Once endgame is confirmed, do not let a missed colour gate
            ; hide the exit buttons (or fail their pre-click recheck).
            rows := ReadOcrRows(240,90,400,150).Clone()
            for row in ReadOcrRows(400,90,565,150)
                rows.Push(row)
            screen := ParseEndScreenRows(rows,geometry,kind="replay")
        }
        if screen.stage="none" && (kind="reward" || gEndHandling) && A_TickCount>=gEndRewardOcrQuietUntil {
            screen := ParseEndRewardRows(ReadOcrRows(300,490,500,525))
            ; A gameplay scene that only looks like the caption must not
            ; start an OCR read on every end-screen check.
            if screen.stage="none"
                gEndRewardOcrQuietUntil := A_TickCount+3000
        }
    }
    gEndScreenCache := screen,gEndScreenAt := A_TickCount
    return screen
}

IsEndGameBlocking() {
    global gEndHandling,gAwaitingReplayMap,gAwaitingLobby
    return gEndHandling || gAwaitingReplayMap || gAwaitingLobby || ReadEndScreen().stage!="none"
}

HasDefeatNext() => ReadEndScreen().stage="next"
HasReplayButton() => ReadEndScreen().stage="replay"

EndGameButtonStillVisible(stage) {
    global gRunning
    return gRunning && ReadEndScreen(true).stage=stage
}

ClickEndGameButton(screen) {
    global gRunning
    hwnd := FindRoblox()
    if !gRunning || !hwnd
        return false
    if !WinActive("ahk_id " hwnd) {
        WinActivate "ahk_id " hwnd
        if !WinWaitActive("ahk_id " hwnd,,1)
            return false
    }
    if !CancelUnitPreview()
        return false
    return ClickRef(screen.x,screen.y,()=>EndGameButtonStillVisible(screen.stage))
}

ReadEndOutcome() {
    for row in ReadOcrRows(175,135,480,225) {
        text := NormalizeWords(row.text)
        if RegExMatch(text,"\bvictory[il1]*\b")
            return "victory"
        if RegExMatch(text,"\bdefeat\b")
            return "defeat"
    }
    return "unknown"
}

TryEndState() {
    global gRunning,gEndHandling,gAwaitingReplayMap,gEndResult,gEndNextClickAt,gMatchReported
    global gEndScreenAt,gEndScreenCache
    global gAwaitingLobby,gQueueMode
    if gAwaitingReplayMap || gAwaitingLobby
        return true
    screen := ReadEndScreen()
    if !gEndHandling && screen.stage="none"
        return false
    if !gEndHandling {
        gEndHandling := true
        SetPhase("Ended")
        ResetIdleKeepAlive()
        ResetUpgradeSelection()
        ResetCardSelection()
        Log("Endgame detected; pausing placements and upgrades.")
    }
    deadline := A_TickCount+60000
    while gRunning && A_TickCount<deadline {
        screen := ReadEndScreen()
        if screen.stage="shopleave" {
            ; "LEAVE THE SHOP?" after the X: the green Leave, never Stay.
            if ClickEndGameButton(screen) {
                Log("Endgame: confirmed Leave on the Village Shop; carrying on with the end screen.")
                gEndScreenAt := 0,gEndScreenCache := 0
                if !ActionPause(600)
                    return false
                continue
            }
        } else if screen.stage="shop" {
            if CloseVillageShop(screen) {
                Log("Endgame: Village Shop X clicked; waiting for its Leave confirmation.")
                gEndScreenAt := 0,gEndScreenCache := 0
                if !ActionPause(600)
                    return false
                continue
            }
        } else if screen.stage="reward" {
            ; Reward popups come before Victory/Defeat; close each one and
            ; let the loop carry on to the result screen.
            if ClickEndGameButton(screen) {
                Log("Endgame: end-game reward popup shown; clicked to continue.")
                gEndScreenAt := 0,gEndScreenCache := 0
                if !ActionPause(600)
                    return false
                continue
            }
        } else if screen.stage="next" {
            if gEndResult="" {
                gEndResult := screen.result!=""?screen.result:ReadEndOutcome()
                Log("Result: " StrUpper(gEndResult) "; visible Next starts the endgame flow.")
                if gEndResult!="unknown"
                    ReportMatchResult(gEndResult="victory")
            }
            if A_TickCount>=gEndNextClickAt {
                if ClickEndGameButton(screen) {
                    Log("Endgame: clicked visible Next; waiting for the match exit buttons.")
                    gEndNextClickAt := A_TickCount+2000
                    gEndScreenAt := 0,gEndScreenCache := 0
                }
            }
        } else if screen.stage="replay" {
            ; The Next screen may have been missed, or its result unreadable:
            ; report before leaving. Next seen (result recorded) = defeat,
            ; Replay without Next = win, unless OCR reads the outcome here.
            if !gMatchReported {
                outcome := gEndResult="victory" || gEndResult="defeat"?gEndResult:ReadEndOutcome()
                if outcome="unknown"
                    outcome := gEndResult=""?"victory":"defeat"
                Log("Result: " StrUpper(outcome) " (reported at Replay).")
                ReportMatchResult(outcome="victory")
            }
            exitButton := gQueueMode?{stage:screen.stage,x:screen.lobby.x,y:screen.lobby.y}:screen
            if ClickEndGameButton(exitButton) {
                gAwaitingLobby := gQueueMode,gAwaitingReplayMap := !gQueueMode
                Log(gQueueMode?"Endgame: Return to lobby selected. Waiting for lobby Play.":"Endgame: right-hand exit button (Replay/Retry/Next) selected. Waiting for the next Vote Start.")
                return true
            }
        }
        if HasVoteStart() {
            gAwaitingReplayMap := true
            return true
        }
        if !ActionPause(200)
            return false
    }
    if gRunning
        Log("Endgame transition still pending; keeping placements and upgrades paused.")
    return false
}

; Wait for Replay to clear, then for a confirmed Vote Start.
WaitForReplayVoteStart() {
    global gAwaitingReplayMap
    deadline := A_TickCount+180000
    Notify("Replay clicked: waiting for the Replay button to disappear.")
    if !WaitFor(() => !HasReplayButton(),180000,250) {
        Notify("The Replay button did not clear.")
        return false
    }
    Notify("Replay loading: waiting for the next Vote Start, on the same or a new map.")
    if !WaitForVoteStart(Max(1000,deadline-A_TickCount)) {
        Notify("Vote Start after Replay was not confirmed.")
        return false
    }
    gAwaitingReplayMap := false
    return true
}
