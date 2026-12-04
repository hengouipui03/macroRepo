global gMatchMode := 0,gQueueMode := false

SaveMatchMode(control,*) {
    global UNIT_SETTINGS_FILE
    try IniWrite control.Text,UNIT_SETTINGS_FILE,"Macro","mode"
}

ReadVisibleFindMatch() {
    global REF_W,REF_H,gRunning
    if !gRunning || !HasMatchmakingPanel() || !(geometry := WindowGeometry())
        return false
    for row in ReadOcrRows(ButtonRegion("FindMatch")*) {
        label := StrReplace(NormalizeWords(row.text)," ")
        ; OCR can lose the initial F against the card artwork.
        if !RegExMatch(label,"^(?:f|-)?indmatch$")
            continue
        return {x:(row.x+row.w/2)*REF_W/geometry.cw,y:(row.y+row.h/2)*REF_H/geometry.ch}
    }
    return false
}

StartQueueMatch(findMatch) {
    global gRunning
    ; The Find Match outline can change under the cursor. Check the panel
    ; using Play Here, then verify the click by waiting for the number prompt.
    if !ClickRef(findMatch.x,findMatch.y,HasMatchmakingPanel)
        return RetryQueueMatch("Find Match could not be clicked.")
    Log("Clicked visible Find Match. Waiting for the number prompt.")
    deadline := A_TickCount+8000,prompt := false
    while gRunning && A_TickCount<deadline {
        geometry := WindowGeometry()
        if !geometry
            return false
        read := ParseQueuePrompt(ReadOcrRows(245,205,555,435,true,3),geometry)
        if read && QueuePromptVisible(read) {
            prompt := read
            if prompt.number!=""
                break
        }
        if !ActionPause(350,false)
            return false
    }
    if !gRunning
        return false
    if !prompt || !QueuePromptVisible(prompt)
        return RetryQueueMatch("The number prompt did not appear after Find Match.")
    if prompt.number=""
        return RetryQueueMatch("The queue number could not be read.",prompt)
    visible := () => QueuePromptVisible(prompt)
    if !ClickRef(prompt.inputX,prompt.inputY,visible) || !BeginInputAction()
        return false
    hwnd := FindRoblox()
    if !gRunning || !hwnd || !WinActive("ahk_id " hwnd) || !visible.Call()
        return false
    try SendEvent prompt.number
    finally EndInputAction()
    if !ClickRef(prompt.submit.x,prompt.submit.y,visible)
        return false
    submittedAt := A_TickCount
    if !WaitFor(() => !visible.Call(),5000,150)
        return RetryQueueMatch("The number prompt stayed open after Submit.",prompt)
    Notify("Queue submitted. Waiting for matchmaking and Vote Start.")
    return submittedAt
}

RetryQueueMatch(reason,prompt := false) {
    global gRunning
    if !gRunning
        return false
    if prompt && QueuePromptVisible(prompt) {
        if !ClickRef(prompt.cancel.x,prompt.cancel.y,() => QueuePromptVisible(prompt))
            || !WaitFor(() => !QueuePromptVisible(prompt),3000,150) {
            if gRunning
                Notify(reason " The number prompt could not be dismissed.")
            return false
        }
    }
    Notify(reason " Checking Find Match again or restarting from Lobby Play.")
    return ActionPause(3000,false) ? "retry" : false
}

; How long a queued match may take to reach Vote Start before the wait hands
; over to RecoverVoteStart (which logs what it finds), and the pause per poll.
global QUEUE_WAIT_LIMIT_MS := 900000,QUEUE_WAIT_POLL_MS := 250
; Queue stages: no banner yet this long after Submit = the queue never started
; (queue again); time between banner/message reads; the longest load after
; "Match found!" before recovery; banner reads in a row that must miss before
; the banner counts as gone.
global QUEUE_START_GRACE_MS := 60000,QUEUE_READ_MS := 2000,QUEUE_LOADING_LIMIT_MS := 180000,QUEUE_BANNER_MISSES := 2
; Fresh queues within one wait when no banner ever shows, before recovery.
global QUEUE_REQUEUE_LIMIT := 3

; The top "Finding a game..." banner, shown for the whole search. Its X
; cancels the search and is never clicked.
HasFindingGameBanner() {
    global gRunning
    if !gRunning
        return false
    for row in ReadOcrRows(230,85,560,150) {
        if RegExMatch(NormalizeWords(row.text),"finding\s*a?\s*game")
            return true
    }
    return false
}

; The short bottom-centre messages once a match is found ("Match found!",
; "Teleporting...").
HasMatchFoundMessage() {
    global gRunning
    if !gRunning
        return false
    for row in ReadOcrRows(200,330,600,500) {
        if RegExMatch(NormalizeWords(row.text),"match\s*found|teleporting")
            return true
    }
    return false
}

; After Submit: finding (the banner) -> match found (the bottom message) ->
; loading -> Vote Start. Lobby Play is no evidence either way: it stays on the
; HUD while matchmaking, which once re-queued a search that took 50 s.
; "Match found!" shows only briefly: the banner going away also means loading.
; No banner and no Vote Start within QUEUE_START_GRACE_MS = the queue never
; started, so it is queued again.
WaitForQueuedMatch(submittedAt) {
    global gRunning,QUEUE_WAIT_LIMIT_MS,QUEUE_WAIT_POLL_MS,QUEUE_START_GRACE_MS,QUEUE_READ_MS,QUEUE_LOADING_LIMIT_MS,QUEUE_BANNER_MISSES,QUEUE_REQUEUE_LIMIT
    stage := "waiting",startedAt := A_TickCount,stageAt := A_TickCount,readAt := 0,misses := 0,loggedAt := 0,requeues := 0
    while gRunning {
        now := A_TickCount
        if now-startedAt>=QUEUE_WAIT_LIMIT_MS {
            Notify("The queued match did not reach Vote Start in " Round(QUEUE_WAIT_LIMIT_MS/60000) " minutes; checking the screen for recovery.")
            return false
        }
        if HasVoteStart() {
            if WaitForVoteStart(1000)
                return true
        } else if now>=readAt {
            readAt := now+QUEUE_READ_MS
            if stage!="loading" && HasMatchFoundMessage() {
                Log("Queue: match found; loading into the match.")
                stage := "loading",stageAt := now
            } else if HasFindingGameBanner() {
                if stage!="finding" {
                    Log(stage="loading"?"Queue: the Finding a game banner is back; still searching.":"Queue: Finding a game...")
                    stage := "finding",stageAt := now,loggedAt := now
                } else if now-loggedAt>=60000 {
                    Log("Queue: still finding a game (" Round((now-stageAt)/1000) " s).")
                    loggedAt := now
                }
                misses := 0
            } else if stage="finding" {
                if ++misses>=QUEUE_BANNER_MISSES {
                    Log("Queue: the Finding a game banner is gone (Match found! not seen); loading into the match.")
                    stage := "loading",stageAt := now,misses := 0
                }
            } else if stage="waiting" && now-stageAt>=QUEUE_START_GRACE_MS {
                if requeues>=QUEUE_REQUEUE_LIMIT {
                    Notify("No Finding a game banner after " requeues " fresh queues; checking the screen for recovery.")
                    return false
                }
                requeues += 1
                Notify("No Finding a game banner and no Vote Start " Round(QUEUE_START_GRACE_MS/1000) " s after Submit; the queue did not start. Queuing again (" requeues "/" QUEUE_REQUEUE_LIMIT ").")
                submittedAt := TryStartFromLobby()
                if !submittedAt
                    return false
                stage := "waiting",stageAt := A_TickCount
            } else if stage="loading" && now-stageAt>=QUEUE_LOADING_LIMIT_MS {
                Notify("Match found, but no Vote Start " Round(QUEUE_LOADING_LIMIT_MS/1000) " s later; checking the screen for recovery.")
                return false
            }
        }
        if !ActionPause(QUEUE_WAIT_POLL_MS,false)
            break
    }
    return false
}

; The number and input are stacked between the two button centres. Measure
; the layout in client pixels before scaling to the macro's reference size.
ParseQueuePrompt(rows,geometry) {
    global REF_W,REF_H
    submit := 0,cancel := 0,numbers := []
    for row in rows {
        word := Trim(row.text),point := {x:row.x+row.w/2,y:row.y+row.h/2}
        if StrLower(word)="submit"
            submit := point
        else if StrLower(word)="cancel"
            cancel := point
        else if RegExMatch(word,"^[0-9]{1,8}$") {
            point.number := word
            numbers.Push(point)
        }
    }
    if !submit || !cancel
        return false
    gap := cancel.x-submit.x
    if gap<geometry.cw*.04 || gap>geometry.cw*.24 || Abs(cancel.y-submit.y)>gap*.14
        return false
    centre := (submit.x+cancel.x)/2,number := 0
    for point in numbers {
        rise := submit.y-point.y
        if Abs(point.x-centre)>gap*.25 || rise<gap*.34 || rise>gap*.72
            continue
        if number {
            number := 0
            break
        }
        number := point
    }
    sx := REF_W/geometry.cw,sy := REF_H/geometry.ch
    return {number:number?number.number:"",inputX:centre*sx,inputY:number?(number.y+submit.y)/2*sy:0,
        submit:{x:submit.x*sx,y:submit.y*sy},cancel:{x:cancel.x*sx,y:cancel.y*sy}}
}

QueuePromptVisible(prompt) {
    left := prompt.submit,right := prompt.cancel
    frame := RefPixels(left.x-13,Min(left.y,right.y)-7,right.x+13,Max(left.y,right.y)+7)
    return frame.valid && UnitPanelColourHits(frame,left.x-13,left.y-7,left.x+13,left.y+7,IsUiGreen)>=4
        && UnitPanelColourHits(frame,right.x-13,right.y-7,right.x+13,right.y+7,IsUiRed)>=4
}
