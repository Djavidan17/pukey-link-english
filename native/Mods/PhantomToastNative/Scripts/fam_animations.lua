-- Stock resources are referenced in place. IDs match the local animation index.
local fam = {}
local movieRoot = "/Game/Bacchus/Movie/Fam/"
local animationRoot = "/Game/Bacchus/Art/Character/Fam/Animation/"
local movies = {
    B01 = "BOW_A", H01 = "SHUFFLE_A_TYPEB", W01 = "WIN_A_TYPEB", T01 = "RULE_CUTIN",
    C01 = "CHEERS_A_TYPEA", C02 = "CHEERS_A_TYPEA_Still", C03 = "CHEERS_A_TYPEB",
    C04 = "CHEERS_A_TYPEC_01", C05 = "CHEERS_A_TYPEC_02",
    D01 = "DRINK_A_KEY", D02 = "DRINK_A_TYPEA_01", D03 = "DRINK_A_TYPEA_02",
    D04 = "DRINK_A_TYPEC_01", D05 = "DRINK_A_TYPEC_02", D06 = "DRINK_B_TYPEA_01", D07 = "DRINK_B_TYPEA_02",
    P03 = "PUKE_A_03", P04 = "PUKE_A_04", P05 = "PUKE_A_05", P06 = "PUKE_A_06",
    R01 = "RESULT_A_TYPEA_02", R02 = "RESULT_A_TYPEB_02", R03 = "RESULT_A_TYPEC",
    I18 = "STANDBY_A_TYPEB_01", I19 = "STANDBY_A_TYPEB_02", I20 = "STANDBY_A_TYPEC_01",
    I21 = "STANDBY_A_TYPEC_03", I22 = "STANDBY_A_TYPEC_04", I23 = "STANDBY_A_TYPEC_05",
    I24 = "STANDBY_A_TYPEC_06", I25 = "STANDBY_A_TYPEC_07"
}
local layers = {
    P01 = "PF_FAM_PUKE_A_01", P02 = "PF_FAM_PUKE_A_02", W02 = "PF_FAM_WIN_A_TYPEA"
}
fam.movies, fam.layers = {}, {}
for code, name in pairs(movies) do fam.movies[code] = movieRoot .. "T_FAM_" .. name end
for code, name in pairs(layers) do fam.layers[code] = animationRoot .. name .. "/" .. name .. "_" end
for n, variant in ipairs({ "A", "B", "C" }) do
    fam.movies["S0" .. n] = movieRoot .. "T_FAM_SUGGEST_A_TYPE" .. variant
    fam.movies["Y0" .. n] = movieRoot .. "T_FAM_YES_A_TYPE" .. variant
    fam.layers["R0" .. (n + 3)] = animationRoot .. "FP_FAM_RESULT_A_TYPE" .. variant .. "_01_"
end
local direct = {
    Bow = "B01", Shuffle = "H01", ["Win.A"] = "W02", ["Win.B"] = "W01",
    ["Cheers.1frame"] = "C02", FinalCheers = "C05", FinalDrink = "D05", FinalResult = "I25",
    ["Drink.Key"] = "D01",
    drunk = "P04", overkill = "P06", eliminated = "I25"
}
for n, expression in ipairs({ "Default", "Smile", "Grin", "Yami.Smile", "Happy", "EyesClosed", "Surprised",
    "Sad", "Serious", "Yami.Serious", "LookAway", "Shy", "Tears", "Comical.RoundEyes", "Comical.SquintEyes",
    "Close", "Blink" }) do
    local code = ("I%02d"):format(n)
    direct["Idle." .. expression] = code
    local suffix = n == 16 and "CLOSE" or n == 17 and "MABATAKI" or ("%02d"):format(n)
    local name = "T_FAM_STANDBY_A_TYPEA_" .. suffix
    fam.movies[code] = movieRoot .. "STANDBY_A_TYPEA_20261014/" .. name .. (n == 16 and "D" or "") .. "/" .. name
end

-- CT_MovieSource_Fam_V3. Party has no story chapter, use the repeatable level 5 table.
local bands = {
    { 9 }, { 9, 27 }, { 14, 27, 41 }, {}, { 19, 36, 55 }
}
local idle = { "I01", "I03", "I19", "I18" }
local result = {
    ["Result.Weak"] = { "R04", "R05", "R06", "R06" },
    ["Result.Strong"] = { "R01", "R02", "R03", "I25" },
    Suggest = { "S01", "S02", "S03", "I23" },
    ["Suggest.Yes"] = { "Y01", "Y02", "Y03", "I24" }
}
local drinking = {
    Cheers = { "C01", "C03", "C04" },
    ["Drink.Weak"] = { "D02", "D06", "D04" },
    ["Drink.Strong"] = { "D03", "D07", "D05" }
}
function fam.context(view, intox)
    local settings = view.settings or {}
    local level = settings.mode == "party" and 5 or settings.stage or 1
    local round = view.round or (view.last and view.last.round) or 0
    local tenth = level == 5 and round > 0 and round % 10 == 0
    local value = intox or 0
    local phase = 0
    for _, threshold in ipairs(bands[level]) do
        if value >= threshold then phase = phase + 1 end
    end
    if level == 4 or tenth then phase = 4 end
    return { level = level, phase = phase, value = value, tenth = tenth, round = round }
end

function fam.select(event, ctx)
    if direct[event] then return direct[event] end
    local phase = ctx.phase
    if event == "Idle" then
        if phase == 4 then return ctx.value >= 36 and "I20" or "I21" end
        return idle[phase + 1]
    end
    if event == "Puke" then
        return ctx.tenth and "I22" or ({ "P01", "P02", "P03", "P05", "P03" })[ctx.level]
    end
    if drinking[event] then
        return drinking[event][phase == 4 and 3 or phase >= 2 and 2 or 1]
    end
    if result[event] then
        if ctx.level == 1 and event == "Result.Weak" then return "R05" end
        return result[event][math.max(1, phase)]
    end
end

-- CS_FamAnim_Drink_* starts the corresponding voice script partway through each take.
local voiceAt = { D02 = 1.8, D03 = 2.2, D04 = 3.2, D05 = 3.4, D06 = 2.6, D07 = 2.6 }
local function voice(family, phase, index)
    return ("Voice/BATTLE_%s_PHASE%03d_%03d"):format(family, phase, index * 10)
end
function fam.sound(event, code, ctx, cup)
    local phase, seed = ctx.phase, math.max(0, ctx.round - 1) + (cup or 0)
    if event == "Cheers" then
        local variant = phase == 4 and 40 or phase >= 2 and 20 or 0
        return voice("CHEERS", variant, seed % (variant == 0 and 5 or 6)), 0
    elseif event == "FinalCheers" then return voice("CHEERS", 999, 0), 0
    elseif event == "FinalDrink" then return voice("D-HIGH", 0, 0), 4.1
    elseif voiceAt[code] then
        local strong = event == "Drink.Strong"
        return voice(strong and "D-HIGH" or "D-LOW", phase == 4 and 40 or 0,
            seed % (strong and (phase == 4 and 6 or 5) or 4)), voiceAt[code]
    elseif code == "P06" then return "SE/LEVEL4_OVERKILL_PUKE_SE", 0
    elseif code == "P04" then return voice("WIN", 10, seed % 2 == 0 and 1 or 3), 0
    elseif code == "W02" then return "SE/FamPunch", 0.5 end
end

local ruleVoices = { water = "CHASER", spirit = "SPIRYTUS", asta = "ASTARQUIL", sudden = "SUDDENDEATH",
    armageddon = "ARMAGEDDON", chaos = "CHAOS", fog = "FOG", limit = "LIMIT", ban = "NG", hangover = "HANGOVER",
    double = "DOUBLE", triple = "TRIPLE", decree = "DECREE", last = "LAST", favor = "BLESS", tax = "TAX" }
function fam.ruleVoice(rules, round)
    local group = #rules > 1 and "COMBO" or rules[1] and ruleVoices[rules[1].key]
    if group then return ("Voice/BATTLE_F-TRICK_%s_%03d"):format(group, ((round - 1) % (#rules > 1 and 10 or 2)) * 10) end
end
return fam
