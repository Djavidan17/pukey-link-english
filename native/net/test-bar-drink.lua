local base=...
package.path=base.."/?.lua;"..package.path
local drink=require("bar_drink")
local function valid(obj) return type(obj)=="table" and not obj.invalid end
function FText(str) return {ToString=function() return str end} end
function StaticFindObject(path)
    assert(path=="/Script/Bacchus.EBCS_BoardLiquidSide")
    return {ForEachName=function(_,step)
        step(FText("Side::Right"),0)
        step(FText("Side::Left"),1)
    end}
end
local function label(text)
    return {
        value=text,GetText=function(self) return FText(self.value) end,
        SetText=function(self,t) self.value=t:ToString() end
    }
end
local function score(cap)
    return {TextBlock_Score=label("0"),TextBlock_MAX=label(cap)}
end
local function newScene(fam,player)
    local commands={}
    for i,kind in ipairs({"FadeOut","PrepareBoardDrinkPreview","WaitSelectGlass","ShowBoardDrinkPreview",
        "Wait","EndBoardDrinkPreview","Dialogue"}) do
        commands[i]={GetAddress=function() return i end,GetFullName=function() return "BCS_ChobiCommand_"..kind.." /session.script.cmd_"..i end}
    end
    local face={Score_Fam=score("6"),Score_Player=score("15")}
    local board={
        Widget={GetUserWidgetObject=function() return face end,
            RequestRenderUpdate=function(self) self.redraws=(self.redraws or 0)+1 end},
        GetAddress=function() return 1000 end,changes=0,
        SnapLiquidFill=function(self,side,value) self[side]=value end,
        SetLiquidTargetFill=function(self,side,value) self.changes=self.changes+1; self[side]=value end,
    }
    local s={valid=valid,main={Board=board},state={player=player,fam=fam},cap=require("tavern").famLimit,
        script={RuntimeCommands={ForEach=function(_,step)
            for i,command in ipairs(commands) do step(i,{get=function() return command end}) end
        end}}}
    drink.start(s,s.script)
    return s,face,board,function(i) drink.step(s,commands[i]) end
end
local s,f,b,step=newScene(2,10)
step(1)
assert(not b.Widget.redraws)
step(3)
assert(f.Score_Fam.TextBlock_Score.value=="2" and f.Score_Player.TextBlock_Score.value=="10")
assert(f.Score_Fam.TextBlock_MAX.value=="4" and f.Score_Player.TextBlock_MAX.value=="∞")
assert(b[1]==2/4 and b[0]==10/14)
step(3)
assert(b.Widget.redraws==1 and b.changes==0)
step(5) -- preview executed between two successive UI updates
step(5)
assert(s.state.fam==3 and s.state.player==11 and not s.state.away)
assert(b[1]==3/4 and b[0]==11/15 and b.changes==2 and b.Widget.redraws==2)
f.Score_Player.TextBlock_Score.value="0"
step(5)
assert(f.Score_Player.TextBlock_Score.value=="11" and b.changes==2)
step(6)
step(7)
assert(s.state.fam==3 and s.state.player==11)
drink.start(s,s.script)
step(2)
step(4)
step(5)
step(6)
assert(s.state.fam==4 and s.state.player==12 and s.state.away)
assert(b[1]==1 and b[0]==12/16)
local other,_,otherBoard,advance=newScene(0,0)
advance(3)
advance(nil)
assert(other.state.fam==0 and other.state.player==0 and otherBoard[0]==0 and otherBoard[1]==0)
drink.start(other,other.script)
advance(7) -- fast-forward skipped close-up
advance(7)
assert(other.state.player==1 and other.state.fam==1 and s.state.player==12)
local high,_,missing,tick=newScene(1,25)
missing.invalid=true
tick(5)
assert(high.state.player==26 and high.state.fam==2 and not high.state.away)
missing.invalid=false
tick(5)
assert(missing[0]==26/30 and missing[1]==2/4)
print("Local bar drink: native board, liquids, cancellation, repeated cups, skipping, privacy and no player cap passed")
