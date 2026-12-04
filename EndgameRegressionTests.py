"""Exercise the real endgame flow with simulated screens; never send input."""
from pathlib import Path
import os
import re
import subprocess

ROOT = Path(__file__).resolve().parent
RUNTIME = os.environ.get("AHK_RUNTIME", r"C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe")
logic = (ROOT / "Endgame.ahk").read_text(encoding="utf-8-sig")

# Keep the parser, cache, pre-click recheck and state machine intact. Replace
# screen capture/classification and input with a sequence of visible screens.
for name in ["EndScreenColours", "ClickEndGameButton", "CloseVillageShop"]:
    logic, count = re.subn(r"^" + name + r"\([^\n]*\) \{\n.*?^\}", "", logic,
                           flags=re.M | re.S)
    assert count == 1, name
logic = logic.replace("A_TickCount", "testNow")

fixture = r'''
#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, Off
global testNow := 10000,gRunning := true,gQueueMode := false,gMatchReported := false
global scenes := [],sceneIndex := 1,clicks := [],reports := [],logs := [],ocrCalls := 0
global geometry := {cw:1385,ch:936},stopAt := 0,changeBeforeClick := false,lastX := 0,managerCloses := 0,leaveX := 0,leaveY := 0,shopWords := "title"
try {
    ; No reward: Next goes straight to the chosen exit, even when colours
    ; miss the exit menu or mistake its background for the Next screen.
    for queue in [false,true] {
        for kind in ["replay","none","next"] {
            Start([Scene("next","next"),Scene("replay",kind)],queue)
            Assert(TryEndState(),"exit flow stalled with colour classification " kind)
            Assert(ClicksAre("next," (queue?"lobby":"replay")),"extra clicks without rewards")
            Assert(gAwaitingLobby=queue && gAwaitingReplayMap=!queue,"wrong exit wait state")
            Assert(reports.Length=1 && reports[1],"victory not reported once")
        }
    }
    ; Multiple optional rewards before the result, and a late reward after
    ; Next, each get one confirmed click before normal exit handling resumes.
    for result in ["victory","defeat"] {
        Start([Scene("reward","reward"),Scene("reward","reward"),
               Scene("next","next",result),Scene("reward","none"),Scene("replay","none")])
        Assert(TryEndState(),"reward sequence stalled")
        Assert(ClicksAre("reward,reward,next,reward,replay"),"reward/menu click order changed")
        Assert(reports.Length=1 && reports[1]=(result="victory"),"result reporting changed")
    }
    ; The right-hand exit button is found by position, whatever its word:
    ; Retry and Next (Misty Village) click the same spot as Replay.
    for word in ["Retry","Next","Replay"] {
        Start([Scene("next","next"),Scene("replay","replay","victory",word)])
        Assert(TryEndState() && ClicksAre("next,replay") && Abs(lastX-490)<0.01,"right-hand " word " was not clicked")
        Assert(gAwaitingReplayMap && !gAwaitingLobby,"right-hand " word " did not wait for Vote Start")
    }
    ; An unread word: the colours confirm a button right of Return to lobby,
    ; so its mirrored position is clicked...
    Start([Scene("next","next"),Scene("replay","replay","victory","")])
    Assert(TryEndState() && ClicksAre("next,replay") && Abs(lastX-480)<0.01,"unread right-hand button was not mirrored")
    ; ...but never without that colour evidence.
    Start([Scene("next","next"),Scene("replay","none","victory","")])
    stopAt := testNow+20000
    Assert(!TryEndState() && ClicksAre("next"),"right-hand button clicked blind")
    ; Queue mode still leaves through Return to lobby.
    Start([Scene("replay","replay","victory","Retry")],true)
    Assert(TryEndState() && ClicksAre("lobby"),"queue exit changed by the right-hand button")

    ; The Village Shop over the result modal: the unit manager is closed first,
    ; then the shop's X, then the normal Next and exit follow.
    Start([Scene("shop","covered"),Scene("shopleave","covered"),Scene("next","next"),Scene("replay","replay")])
    Assert(TryEndState() && ClicksAre("shop,shopleave,next,replay") && managerCloses=1,"Village Shop not closed (X, then Leave) before the result screen")
    Assert(Abs(leaveX-329)<0.01 && Abs(leaveY-343)<0.01,"Leave was not the clicked confirmation button")
    ; The outlined title can read as "pVillage" or not at all: the small print
    ; ("Only Defenses you can afford ...") identifies the shop too.
    for variant in ["glued","print"] {
        shopWords := variant
        Start([Scene("shop","covered"),Scene("shopleave","covered"),Scene("next","next"),Scene("replay","replay")])
        Assert(TryEndState() && ClicksAre("shop,shopleave,next,replay"),"Village Shop (" variant ") not recognised")
    }
    shopWords := "title"
    ; The shop over the exit row: it is read first (the exit row once won the
    ; pre-click recheck and cancelled the X click), then the exit as usual.
    Start([Scene("shop","replay"),Scene("shopleave","replay"),Scene("replay","replay")])
    Assert(TryEndState() && ClicksAre("shop,shopleave,replay"),"Village Shop over the exit row was not closed first")
    Assert(reports.Length=1,"result not reported after the Village Shop")
    ; A lit Next area without the shop's title is never clicked as the shop.
    Start([Scene("none","covered")])
    stopAt := testNow+5000
    Assert(!TryEndState() && !clicks.Length,"covered screen without the shop title was clicked")

    ; Directly observing the exit menu still uses the configured queue mode.
    Start([Scene("replay","replay")],true)
    Assert(TryEndState() && ClicksAre("lobby"),"direct exit menu was blocked by reward handling")

    ; A delayed transition must be polled, never clicked blindly. Stop the
    ; fixture after 20 simulated seconds while no recognized screen appears.
    Start([Scene("next","next"),Scene("none","none")])
    stopAt := testNow+20000
    Assert(!TryEndState() && ClicksAre("next"),"blank transition triggered blind reward clicks")
    Assert(gEndHandling && !gAwaitingReplayMap && !gAwaitingLobby,"pending endgame lost its latch")

    ; A reward disappearing while the cursor moves must fail its recheck:
    ; the next iteration handles Next instead of clicking stale coordinates.
    Start([Scene("reward","reward"),Scene("next","next"),Scene("replay","none")])
    changeBeforeClick := true
    Assert(TryEndState() && ClicksAre("next,replay"),"stale reward click was sent")

    ; Normal gameplay keeps the cheap colour gate and does not start OCR or
    ; endgame handling. The stop guard also rejects input.
    Start([Scene("none","none")])
    Assert(!TryEndState() && !ocrCalls && !gEndHandling && !clicks.Length,"gameplay behaviour changed")
    gRunning := false
    Assert(!EndGameButtonStillVisible("none"),"stopped macro allowed input")
    ResetEndGameFlow()
    Assert(!gEndHandling && !gAwaitingReplayMap && !gAwaitingLobby && !gEndScreenCache,"reset left endgame state behind")
    FileAppend "PASS: Village Shop closed (manager first) before the result, right-hand exit button by position (Replay/Retry/Next/unread), optional/multiple/late rewards, both exits, missed/misclassified exit colours, result reporting, delayed transitions without blind clicks, stale-click recheck, gameplay gate and stop/reset.`n","*","UTF-8"
    ExitApp 0
} catch as err {
    FileAppend "FAIL: " err.Message "`n" err.Stack "`n","*","UTF-8"
    ExitApp 1
}
Assert(value,message) {
    if !value
        throw Error(message)
}
Scene(stage,kind,result := "victory",right := "Replay") => {stage:stage,kind:kind,result:result,right:right}
Start(sequence,queue := false) {
    global scenes,sceneIndex,clicks,reports,logs,ocrCalls,gRunning,gQueueMode,gMatchReported,testNow,stopAt,changeBeforeClick,managerCloses
    ResetEndGameFlow()
    scenes := sequence,sceneIndex := 1,clicks := [],reports := [],logs := [],ocrCalls := 0,managerCloses := 0
    gRunning := true,gQueueMode := queue,gMatchReported := false,testNow += 10000
    stopAt := 0,changeBeforeClick := false
}
ClicksAre(expected) {
    global clicks
    actual := ""
    for clicked in clicks
        actual .= (actual=""?"":",") clicked
    return actual=expected
}
WindowGeometry() => geometry
RefPixels(*) => {valid:true}
EndScreenColours(*) => scenes[sceneIndex].kind
Row(text,x,y) {
    global geometry
    return {text:text,x:(x-10)*geometry.cw/800,y:(y-5)*geometry.ch/600,
            w:20*geometry.cw/800,h:10*geometry.ch/600}
}
ReadOcrRows(x1,y1,x2,y2,*) {
    global scenes,sceneIndex,ocrCalls
    ocrCalls += 1
    screen := scenes[sceneIndex]
    if x1=250 && screen.stage="next"
        return [Row("Next",320,405)]
    if x1=240 && screen.stage="replay"
        return [Row("Return to lobby",320,120)]
    if x1=400 && screen.stage="replay"
        return screen.right="" ? [] : [Row(screen.right,490,120)]
    if x1=250 && y1=190 && screen.stage="shop" {
        if shopWords="glued"
            return [Row("pVillage",380,211),Row("Shop!",440,211)]
        if shopWords="print"
            return [Row("Only",300,330),Row("Defenses",340,330),Row("you",380,330),Row("can",400,330),Row("afford",430,330)]
        return [Row("Village",380,211),Row("Shop!",440,211)]
    }
    if x1=250 && y1=190 && screen.stage="shopleave"
        return [Row("Village",380,211),Row("Shop!",440,211),Row("LEAVE",330,257),Row("THE",400,257),Row("SHOP?",460,257),
                Row("once",350,300),Row("you",380,300),Row("leave.",410,300),Row("Leave",329,343),Row("Stay",470,343)]
    if x1=300 && screen.stage="reward"
        return [Row("(Click anywhere to continue)",400,508)]
    if x1=175 && screen.stage="next"
        return [Row(screen.result,320,180)]
    return []
}
ClickEndGameButton(screen) {
    global gRunning,scenes,sceneIndex,clicks,changeBeforeClick,lastX,leaveX,leaveY
    if screen.stage="shopleave"
        leaveX := screen.x,leaveY := screen.y
    if changeBeforeClick {
        sceneIndex += 1,changeBeforeClick := false
    }
    if !EndGameButtonStillVisible(screen.stage)
        return false
    if screen.stage="replay"
        Assert(Abs(screen.y-120)<0.01 && (Abs(screen.x-320)<0.01 || Abs(screen.x-490)<0.01 || Abs(screen.x-480)<0.01),"exit coordinates changed")
    lastX := screen.x
    clicks.Push(screen.stage="replay" && screen.x<400?"lobby":screen.stage)
    if sceneIndex<scenes.Length
        sceneIndex += 1
    return true
}
ActionPause(ms) {
    global testNow,stopAt,gRunning
    testNow += ms
    if stopAt && testNow>=stopAt
        gRunning := false
    return gRunning
}
Log(text) => logs.Push(text)
ReportMatchResult(won) {
    global reports,gMatchReported
    reports.Push(won),gMatchReported := true
}
CloseVillageShop(screen) {
    global managerCloses
    managerCloses += 1
    return ClickEndGameButton(screen)
}
NormalizeWords(text) => Trim(RegExReplace(StrLower(text),"[^a-z0-9]+"," "))
SetPhase(*) => true
ResetIdleKeepAlive(*) => true
ResetUpgradeSelection(*) => true
ResetCardSelection(*) => true
HasVoteStart(*) => false
WaitFor(*) => false
WaitForVoteStart(*) => false
Notify(*) => 0
'''

if __name__ == "__main__":
    target = ROOT / "cache" / "endgame-regression.ahk"
    target.parent.mkdir(exist_ok=True)
    target.write_text(fixture + "\n" + logic, encoding="utf-8-sig")
    result = subprocess.run([RUNTIME, "/ErrorStdOut=UTF-8", str(target)],
                            capture_output=True, timeout=30)
    print(result.stdout.decode("utf-8-sig"), end="")
    print(result.stderr.decode("utf-8-sig"), end="")
    raise SystemExit(result.returncode)
