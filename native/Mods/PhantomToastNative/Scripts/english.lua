-- The refereed server and hosts running the original mod send Chinese text.
-- Translate it on arrival, so every table reads the same in this build.
local english={quickRoom="快速房间"}

local exact={
    ["傲慢之魂Ⅴ"]="Prideful Soul V",
    ["怠惰之魂Ⅴ"]="Slothful Soul V",
    ["色欲之魂Ⅴ"]="Lustful Soul V",
    ["愤怒之魂Ⅴ"]="Wrathful Soul V",
    ["贪婪之魂Ⅴ"]="Greedy Soul V",
    ["嫉妒之魂Ⅴ"]="Envious Soul V",
    ["暴食之魂Ⅴ"]="Gluttonous Soul V",
    ["醉鬼之魂"]="Drunkard's Soul",
    ["受祝福之魂"]="Blessed Soul",
    ["慈爱之魂"]="Benevolent Soul",
    ["希望之魂"]="Hopeful Soul",
    ["信仰之魂"]="Faithful Soul",
    ["深思之魂"]="Prudent Soul",
    ["正义之魂"]="Just Soul",
    ["勇气之魂"]="Courageous Soul",
    ["秩序之魂"]="Disciplined Soul",
    ["受诅咒之魂Ⅰ"]="Cursed Soul I",
    ["受诅咒之魂Ⅱ"]="Cursed Soul II",
    ["受诅咒之魂Ⅲ"]="Cursed Soul III",
    ["查验"]="Check",
    ["私下查看一杯酒的类型和实际度数，高等级可能额外查验一杯。"]="Secretly see one glass's drink and actual ABV. Higher levels may check a second glass.",
    ["双杯双饮"]="Double-Fist",
    ["多选一杯，立即选杯。本轮结算额外获得一张查验。"]="Drink one extra glass and choose your glasses now. Gain an extra Check when the round settles.",
    ["冷静"]="Cool Off",
    ["降低当前醉酒值，同时降低上限。"]="Lower your current intoxication, but also your max.",
    ["恶魔的祝福"]="Demon's Blessing",
    ["将指定余杯的度数乘以卡牌倍率。"]="Multiply the ABV of one remaining glass by the card's multiplier.",
    ["错乱之钟"]="Bell of Confusion",
    ["分别判定尚未行动的其他玩家。每次命中多选一杯，可叠加，不禁牌。"]="Rolls separately for each other player yet to act. Each hit adds one glass they must drink. Stacks, and they can still play cards.",
    ["碎杯破局"]="Breakthrough",
    ["砸掉一杯，应选杯数减一，归零自动结束行动。之后只能再用碎杯破局或选杯。多人模式禁止下一位出牌，自罚禁用。"]="Smash a glass and drink one fewer; at zero your turn ends. Afterwards you can only play Breakthrough or pick glasses. The next player can't play cards. Not usable in penalty rounds.",
    ["兴奋剂"]="Doping",
    ["本轮每喝一杯，抽牌时获得一张同等级的「恶魔之肝」。"]="For each glass you drink this round, draw one Demon's Liver of the same level.",
    ["恶魔之肝"]="Demon's Liver",
    ["只减每杯新增的醉意，最低减到 0。水仍能醒酒。可叠加，参与两次结算后消失。"]="Reduces the intoxication gained from each glass, down to 0. Water still sobers you up. Stacks. Lasts for two of your settlements.",
    ["烂醉"]="Bad Buzz",
    ["持有时自动生效。每杯增加醉酒值，两回合后消失。"]="Active while held. Every glass adds extra intoxication. Disappears after two rounds.",
    ["天堂地狱"]="Heaven or Hell",
    ["抛币将指定余杯变为水或地狱生命之水。"]="Flip a coin to turn one remaining glass into Water or Hellspirytus.",
    ["呕吐之吻"]="Pukey Kiss",
    ["按出牌顺序，把本轮饮酒变化连同先前收到的部分全部转给目标。每张吻只结算一次。"]="Pass this round's intoxication change, plus any you've been passed, to a target. Kisses resolve once each, in the order played.",
    ["重置一饮"]="Resetting Shot",
    ["只将本牌换成一张随机可获得的酒诡。其他手牌不变。"]="Turn this card into a random obtainable card. The rest of your hand is unchanged.",
    ["地狱味美思"]="Hellmouth",
    ["地狱龙舌兰"]="Hellquila",
    ["水"]="Water",
    ["地狱生命之水"]="Hellspirytus",
    ["路西法苦艾酒"]="Lucifabsinthe",
    ["贝尔芬格蜂蜜酒"]="Belphemead",
    ["阿斯莫德杏仁酒"]="Asmoretto",
    ["撒旦伏特加"]="Satavodka",
    ["玛门君度"]="Mammotreau",
    ["利维坦阿夸维特"]="Leviavit",
    ["别西卜波本"]="Beelzebourbon",
    ["阿斯塔龙舌兰"]="Astaquila",
    ["双倍"]="Double",
    ["本轮酒的度数翻倍。"]="All drinks have double ABV this round.",
    ["三倍"]="Triple",
    ["本轮酒的度数变为三倍。"]="All drinks have triple ABV this round.",
    ["酒后水"]="Water Chaser",
    ["本轮至少出现一杯水。"]="At least one glass of Water appears this round.",
    ["本轮至少出现一杯地狱生命之水。"]="At least one glass of Hellspirytus appears this round.",
    ["规则指定的席位醉酒值减半，并新增一杯与减半值同度数的酒。"]="The marked player's intoxication is halved, and a drink with that halved value as its ABV is added.",
    ["混沌诡计"]="Chaos Trick",
    ["将受影响玩家的手牌随机替换。"]="Randomly replaces the cards in affected players' hands.",
    ["殊死一搏"]="Sudden Death",
    ["只提供度数至少为5的酒。"]="Only drinks with 5 or more ABV are served.",
    ["脑雾"]="Brain Fog",
    ["使用酒诡需要的醉酒值额外提高20。"]="Every card requires 20 more intoxication to play.",
    ["末日决战"]="Armageddon",
    ["桌上只出现水和地狱生命之水。"]="Only Water and Hellspirytus are served.",
    ["限制"]="Limit",
    ["本轮只允许使用一种随机酒诡。"]="Only one randomly chosen type of card can be played this round.",
    ["禁止"]="Ban",
    ["随机指定一种酒诡，本轮所有酒客都不能使用该种酒诡。"]="One randomly chosen type of card can't be played by anyone this round.",
    ["恶魔谕令"]="Demon's Decree",
    ["规则指定席位的酒会反向改变醉酒值。"]="For the marked player, drinks change intoxication in the opposite direction.",
    ["终杯宣告"]="Last Call",
    ["规则指定席位本轮只会因超醉而醉倒，否则退回上限下6点。"]="Only an Overkill can knock out the marked player this round. Otherwise they drop back to 6 below their max.",
    ["宿醉"]="Hangover",
    ["每名有手牌的酒客随机一张手牌变为「烂醉 Lv.1」。持有时每杯醉酒值 +1，两回合后消失。"]="One random card in each guest's hand becomes Bad Buzz Lv.1: +1 intoxication per glass while held, gone after two rounds.",
    ["梵的祝福"]="Femme's Blessing",
    ["实际喝过的其他玩家，若杯面总度数低于指定玩家，醉酒上限按两者差值降低，最多降低13点。同度或未喝不扣。"]="Other players who drank a lower total ABV than the marked player lose that difference from their max, up to 13. No loss if equal or if they didn't drink.",
    ["诡计税"]="Trick Tax",
    ["原玩家每使用一张酒诡消耗100金币。"]="The original player pays 100 coins for every card played.",
    ["选魂配置中出现了重复或未知的魂。"]="The soul settings contain a duplicate or unknown soul.",
    ["选魂配置中的候选组或权重无效。"]="The soul settings contain an invalid group or weight.",
    ["快速模式的候选之魂配置无效。"]="The Fast Mode soul settings are invalid.",
    ["守财奴之魂"]="Miser's Soul",
    ["硬币收入 ×2"]="Coin income ×2",
    ["本局生效，支出不变"]="Lasts all match, costs unchanged",
    ["每回合可换一张手牌，基础费用 100 枚"]="Swap one card per round, base cost 100 coins",
    ["每回合可免费换一张手牌"]="Swap one card per round for free",
    ["整局仅自己生效"]="All match, only affects you",
    ["梵·醺儿喝下的酒会醒酒，醉酒度按酒的度数减少。"]="Drinks sober Femme up. Her intoxication drops by each drink's ABV.",
    ["唯有超醉能击倒梵·醺儿。普通醉倒时，醉酒度退回上限以下 6 点。"]="Only an Overkill can knock out Femme. Otherwise she drops back to 6 below her max.",
    ["酒客喝的酒不比梵·醺儿烈时，酒客的醉酒度上限降低 10 点。"]="The Guest's max drops by 10 unless they drink something stronger than Femme.",
    ["梵·醺儿醉酒度减半，酒单加入一杯与减半后醉酒度相同的酒。"]="Femme's intoxication is halved, and a drink with that halved value as its ABV joins the menu.",
    ["酒度、硬币收入、酒客支出和梵诡进度翻倍。梵的支出不变。"]="Doubles ABV, coin income, Guest costs and Femme's Deception progress. Femme's costs stay the same.",
    ["酒度、硬币收入和酒客支出变为三倍。梵的支出不变，下轮触发梵诡。"]="Triples ABV, coin income and Guest costs. Femme's costs stay the same. Triggers a Deception next round.",
    ["梵·醺儿查看酒客手牌，指定本轮唯一可使用的主动酒诡。被动牌照常生效。"]="Femme sees the Guest's hand and picks the only card type that can be played this round. Passive cards still work.",
    ["梵·醺儿查看酒客手牌，指定一种主动酒诡，本轮禁止使用所有同名牌。"]="Femme sees the Guest's hand and picks one card type that can't be played this round.",
    ["酒客使用酒诡所需的醉酒度提高 20 点。"]="The Guest needs 20 more intoxication to play any card.",
    ["酒客每使用一张酒诡，消耗 100 枚硬币。"]="The Guest pays 100 coins for every card played.",
    ["酒客一张随机手牌变为「烂醉」。每杯醉酒度 +1，持续两轮。"]="One random card in the Guest's hand becomes Bad Buzz: +1 intoxication per glass for two rounds.",
    ["醉酒度上限超出房间规则允许范围。"]="The max intoxication is outside the range allowed by the room rules.",
    ["请选择有效的剧情阶段和场次。"]="Choose a valid story stage and bout.",
    ["对局已开始。请使用原浏览器重新连接。"]="The match has started. Reconnect from your original browser.",
    ["房间已满。"]="The room is full.",
    ["对局已开始，请用原浏览器重新连接。"]="The match has started. Reconnect from your original browser.",
    ["硬币不足。"]="Not enough coins.",
    ["当前不能换牌。"]="You can't swap a card right now.",
    ["当前不能免费换牌。"]="You can't use a free swap right now.",
    ["请选择自己的手牌。"]="Choose a card from your own hand.",
    ["无效操作。"]="Invalid action.",
    ["由原玩家决定这一轮的配酒。"]="The original player decides the drinks this round.",
    ["由房主继续。"]="Only the host can continue.",
    ["还没轮到你行动。"]="It isn't your turn yet.",
    ["请选择正确数量的手牌弃置。"]="Choose the correct number of cards to discard.",
    ["请先把手牌弃至上限。"]="Discard down to the hand limit first.",
    ["当前阶段无法执行这个操作。"]="You can't do that in this phase.",
    ["只有房主可以开局。"]="Only the host can start the match.",
    ["至少需要两名玩家。"]="At least two players are needed.",
    ["请等待对方选择。"]="Wait for the other player to choose.",
    ["请选择三个魂。"]="Choose three souls.",
    ["请选择一个魂。"]="Choose one soul.",
    ["请先指定酒诡。"]="Pick a card type first.",
    ["酒客没有主动酒诡，本轮无需指定。"]="The Guest has no active cards, so there is nothing to pick this round.",
    ["请选择酒客手中的一种主动酒诡。"]="Choose an active card from the Guest's hand.",
    ["无效候选。"]="Invalid choice.",
    ["请确认梵诡。"]="Confirm Femme's Deception.",
    ["请确认酒单。"]="Confirm the drink menu.",
    ["请选择你本局的候选之魂。"]="Choose one of your soul options for this match.",
    ["你已经完成本局的选魂。"]="You have already chosen your soul for this match.",
    ["这次轮不到你掷骰。"]="It isn't your turn to roll.",
    ["最高点并列，相关玩家重掷。"]="Tied for highest. Those players roll again.",
    ["淘汰"]="Eliminated",
    ["只有先手玩家可以选定合法方向。"]="Only the first player can choose the direction.",
    ["这轮没有梵诡。"]="There is no Deception this round.",
    ["金币不足。"]="Not enough coins.",
    ["被动牌，无需使用。"]="Passive card, no need to play it.",
    ["本轮跳过出牌。"]="You can't play cards this round.",
    ["已经进入选杯。"]="You are already choosing glasses.",
    ["碎杯后只能继续使用碎杯破局或选杯。"]="After Breakthrough you can only play another one or choose glasses.",
    ["已无需选杯。"]="You have no glasses left to choose.",
    ["自罚轮禁用锤子。"]="Breakthrough can't be played in a penalty round.",
    ["本轮全桌禁用该酒诡。"]="This card is banned for everyone this round.",
    ["本轮限制其他酒诡。"]="Other cards are restricted this round.",
    ["至少需要两只剩余酒杯。"]="At least two glasses must remain.",
    ["本轮已指定呕吐之吻。"]="You already used Pukey Kiss this round.",
    ["未达到醉酒度门槛。"]="Not intoxicated enough.",
    ["你没有这张酒诡。"]="You don't have that card.",
    ["请选择尚未被选的酒杯。"]="Choose a glass that hasn't been taken.",
    ["请选择本轮其他参赛者。"]="Choose another player in this round.",
    ["这只杯已经无法选择。"]="That glass can no longer be chosen.",
    ["该行动已结束。"]="That turn has already ended.",
    ["请选择本回合所需的杯数。"]="Choose the number of glasses required this turn.",
    ["所选的杯子已经无法选择。"]="A chosen glass can no longer be taken.",
    ["超醉"]="Overkill",
    ["醉倒"]="Knocked Out",
    ["同倒平局"]="Double Knockout",
    ["双方同轮醉倒，残机退回，重新开始。"]="Both went down in the same round. Lives are restored and the match restarts.",
    ["请先加入房间。"]="Join a room first.",
    ["与双倍叠加，本轮酒的度数变为六倍。"]="Stacks with Double: all drinks have six times the ABV this round.",
    ["等待行动"]="Waiting for your turn",
    ["平局"]="Draw",
    ["本轮结算后的状态"]="Status after this round settled",
    ["护杯"]="Safe",
    ["本轮只有超醉才会醉倒。"]="Only an Overkill can knock this player out this round.",
    ["反转"]="Reversed",
    ["本轮饮酒带来的醉酒值变化反向结算。"]="Intoxication from drinking is reversed this round.",
    ["禁牌"]="No cards",
    ["酒诡禁用"]="Cards blocked",
    ["本轮不能使用酒诡牌。"]="Can't play cards this round.",
    ["多杯"]="Multi",
    ["多杯饮用"]="Multiple glasses",
    ["护肝"]="Liver",
    ["降限"]="Max down",
    ["超醉处罚"]="Overkill penalty",
    ["梵·醺儿"]="Femme",
    ["该玩家已离开对局。"]="That player has left the match.",
    ["该演出已结束。"]="That animation has already ended.",
    ["对局状态已更新，请再试一次。"]="The match has moved on. Please try again.",
    ["请选择有效的酒杯。"]="Choose valid glasses.",
    ["请选择有效的手牌。"]="Choose valid cards.",
    ["持有时自动生效"]="Active while held",
    ["水和地狱生命之水各有 50% 概率。"]="50% chance each of Water or Hellspirytus.",
    ["本级只查验指定的一杯。"]="Checks only the chosen glass at this level.",
    ["本级不额外获得查验。"]="No extra Check at this level.",
    ["快速房间"]="Quick Room",
    ["酒客的酒馆"]="Guest's Tavern",
    ["酒馆"]="Tavern",
    ["当前无法执行该操作"]="You can't do that right now",
    ["行动超时，已自动选杯。"]="Time ran out. Glasses were chosen for you.",
    ["规则处理失败"]="Rule processing failed",
}

-- Lines with numbers, card names or player names. Captures are translated too.
local patterns={
    {"^酒客 (%d+)$","Guest %1"},
    {"^(.*) 掷出 (%d+)。$","%1 rolled %2."},
    {"^(.*) 已离开对局。$","%1 left the match."},
    {"^本轮仅可使用「(.-)」。$","Only this card can be played this round: %1."},
    {"^本轮禁止使用「(.-)」。$","This card is banned this round: %1."},
    {"^自罚轮开始。$","Penalty round begins."},
    {"^第 (%d+) 轮开始。$","Round %1 begins."},
    {"^额外查验另一杯的概率 (%d+)%%。$","%1%% chance to check another glass."},
    {"^醉意减半 (%d+)%%，结算另获一张 Lv%.1 恶魔之肝的概率 (%d+)%%。$","%1%% chance to halve the intoxication gained. %2%% chance of a Demon's Liver Lv.1 at settlement."},
    {"^醉酒值 −(%d+)，醉酒上限 −(%d+)。$","Intoxication −%1, max −%2."},
    {"^指定杯度数 ×(%d+)。$","Chosen glass: ABV ×%1."},
    {"^命中概率 (%d+)%%。$","%1%% chance to hit."},
    {"^获得 1 张查验的概率 (%d+)%%。$","%1%% chance to gain 1 Check."},
    {"^抽牌阶段另外获得 1 张查验。$","Gain 1 extra Check when drawing."},
    {"^抽牌阶段另外获得 (%d+) 张查验。$","Gain %1 extra Checks when drawing."},
    {"^每张恶魔之肝每杯最多减免 (%d+) 点醉意，持续 2 次结算。$","Each Demon's Liver blocks up to %1 intoxication per glass for 2 settlements."},
    {"^结算发牌后只保留 (%d+) 张查验。$","After settlement you keep only %1 Checks."},
    {"^另获得 1 张查验。$","Also gain 1 Check."},
    {"^另获得 (%d+) 张查验。$","Also gain %1 Checks."},
    {"^每杯最多减免 (%d+) 点醉意，剩余 (%d+) 次结算。$","Blocks up to %1 intoxication per glass. Settlements left: %2."},
    {"^每杯醉酒值 %+(%d+)，剩余 (%d+) 回合。$","Intoxication +%1 per glass. Rounds left: %2."},
    {"^每次使用消耗 (%d+) 枚硬币。$","Costs %1 coins to play."},
    {"^诡计税：出牌后醉酒值 %+(%d+)。$","Trick Tax: intoxication +%1 when played."},
    {"^(.*) 使用了 (.-) Lv%.(%w+)。$","%1 played %2 Lv.%3."},
    {"^钟声命中 (.*)。$","The bell hit %1."},
    {"^(.*) 触发诡计税，醉酒值 %+(%d+)。$","%1 paid the Trick Tax: intoxication +%2."},
    {"^(.*) 超时，弃掉超出手牌上限的 (%d+) 张查验。$","%1 ran out of time and discarded %2 Check card(s) over the hand limit."},
    {"^(.*) 行动超时，系统随机选取 (%d+) 杯。$","%1 ran out of time. Glasses chosen at random: %2."},
    {"^(.*) (%S-)，剩余 (%d+) 残机。$","%1: %2. Lives left: %3."},
    {"^(.*) 赢得酒局。$","%1 wins the match."},
    {"^本轮全桌禁止使用「(.-)」，所有同名牌均受影响。$","%1 can't be played by anyone this round. Every copy is affected."},
    {"^获得时手牌 %+(%d+)$","Cards gained now +%1"},
    {"^开局手牌 %+(%d+)$","Starting cards +%1"},
    {"^醉酒上限 %+(%d+)$","Max intoxication +%1"},
    {"^整局酒诡要求 −(%d+)$","All match: card requirements −%1"},
    {"^本轮使用酒诡后，出牌者的醉酒值按牌的实际等级增加。\n(.*)。$","Playing a card this round raises your intoxication by its actual level.\n%1."},
    {"^本轮需要选择 (%d+) 杯。$","Must choose %1 glasses this round."},
    {"^(%d+) 层。每杯最多减免 (%d+) 点醉意，最低减到 0。最早一层在 (%d+) 次饮酒结算后消失。$","Stacks: %1. Blocks up to %2 intoxication per glass, down to 0. Settlements until the next stack expires: %3."},
    {"^(%d+) 层。每杯醉酒值 %+(%d+)。最早一层在 (%d+) 次饮酒结算后消失。$","Stacks: %1. Intoxication +%2 per glass. Settlements until the next stack expires: %3."},
    {"^本局超醉累计扣减 (%d+) 点醉酒度上限。$","Max intoxication lost to Overkills this match: %1."},
}

local function translate(text)
    if exact[text] then return exact[text] end
    if not text:find("[\228-\233]") then return text end
    for _,rule in ipairs(patterns) do
        local found={text:match(rule[1])}
        if found[1] then
            return (rule[2]:gsub("%%([%d%%])",function(key)
                if key=="%" then return "%" end
                local part=found[tonumber(key)]
                return exact[part] or (part:gsub("^酒客 (%d+)$","Guest %1"):gsub("　","  "))
            end))
        end
    end
end

-- Unknown text is returned unchanged, including names and room titles.
function english.text(text)
    if type(text)~="string" then return text end
    local result=translate(text)
    if result then return result end
    -- Card details can hold two sentences, each with its own numbers.
    local first,second=text:match("^(.-。) (.+)$")
    if first then
        local a,b=translate(first),translate(second)
        if a and b then return a.." "..b end
    end
    return text
end

-- Player names belong to their owners. Only the generated defaults are translated.
local function playerName(name)
    if name=="梵·醺儿" then return "Femme" end
    return type(name)=="string" and name:gsub("^酒客 (%d+)$","Guest %1") or name
end
local function walk(value)
    for key,item in pairs(value) do
        if type(item)=="string" then value[key]=english.text(item)
        elseif type(item)=="table" then walk(item) end
    end
end
function english.view(view)
    if type(view)~="table" then return view end
    local names={}
    for i,player in pairs(type(view.players)=="table" and view.players or {}) do
        if type(player)=="table" then names[i]=playerName(player.name) end
    end
    walk(view)
    for i,name in pairs(names) do view.players[i].name=name end
    return view
end
return english
