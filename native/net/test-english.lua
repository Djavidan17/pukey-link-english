-- Text from the refereed server and Chinese hosts, and the fitting of longer English labels.
local dir=...
package.path=dir.."/?.lua;"..package.path
local english=require("english")
for source,expected in pairs({
    ["查验"]="Check",
    ["酒客 2 使用了 冷静 Lv.MAX。"]="Guest 2 played Cool Off Lv.MAX.",
    ["酒客,二 醉倒，剩余 1 残机。"]="酒客,二: Knocked Out. Lives left: 1.",
    ["钟声命中 酒客 12。"]="The bell hit Guest 12.",
    ["额外查验另一杯的概率 60%。"]="60% chance to check another glass.",
    ["第 3 轮开始。"]="Round 3 begins.",
    ["Plain text"]="Plain text",
    ["未知的文字"]="未知的文字"
}) do
    local result=english.text(source)
    assert(result==expected,source..": "..tostring(result))
end
-- A player may share a name with a card. Their nickname must survive.
local view=english.view({players={{name="查验"},{name="酒客 2"}},rules={{name="脑雾"}},log={"酒客 2 掷出 4。"},round=2})
assert(view.players[1].name=="查验" and view.players[2].name=="Guest 2")
assert(view.rules[1].name=="Brain Fog" and view.log[1]=="Guest 2 rolled 4." and view.round==2)
assert(english.text(nil)==nil and english.view(nil)==nil)

local fit=require("text_fit")
local text,size=fit.layout("OK",200,60,24)
assert(text=="OK" and size==24)
text,size=fit.layout("A considerably longer label",200,60,24)
assert(size<24 and fit.em(text:gsub("\n.*",""))*size*4/3<=200)
for _,line in ipairs(fit.wrap("Drinks sober Femme up. "..("酒"):rep(30),12)) do
    assert(line~="" and fit.em(line)<=12,line)
end
function FText(s) return {ToString=function() return s end} end
local updates=0
local label={Font={Size=20},SetFont=function(self,f) self.Font={Size=f.Size} end,
    SetText=function(self,v) updates=updates+1;self.value=v:ToString() end}
fit.set(fit.track(label,120,40),"A considerably longer label")
local small=label.Font.Size
assert(small<20)
fit.set(label,"A considerably longer label")
assert(updates==1,"Unchanged text must not trigger a new layout")
fit.set(label,"OK")
assert(label.value=="OK" and label.Font.Size==20,"Short text returns to the original size")
print("English text on arrival, nicknames and label fitting passed")
