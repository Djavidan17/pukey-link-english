-- English lines are longer than the Chinese ones these layouts were drawn for.
-- Widths are estimates, because Slate only measures text after a layout pass.
local fit={}
local boxes=setmetatable({},{__mode="k"})
local minimum=10
-- In-game GetDesiredSize measured 44.3 units per 20 pt line at 2560x1440.
local lineHeight=2.25

local function glyph(cp)
    if cp>=0x2E80 then return 1 end
    if cp>=128 then return .7 end
    local c=string.char(cp)
    if c==" " then return .3 end
    if c:find("[iljtfrI.,;:'!|%(%)%[%]]") then return .38 end
    if c:find("[MWmw@%%]") then return .92 end
    if c:find("[%u%d]") then return .68 end
    return .56
end
function fit.em(text)
    local width=0
    for _,cp in utf8.codes(text) do width=width+glyph(cp) end
    return width
end

-- Break at spaces. A word wider than the line, such as a Chinese name, is split.
function fit.wrap(text,limit)
    local lines={}
    for paragraph in (text.."\n"):gmatch("(.-)\n") do
        local line=""
        for word in paragraph:gmatch("%S+") do
            local joined=line=="" and word or line.." "..word
            if fit.em(joined)<=limit then line=joined
            else
                if line~="" then lines[#lines+1]=line end
                line=""
                for _,cp in utf8.codes(word) do
                    local char=utf8.char(cp)
                    if line~="" and fit.em(line..char)>limit then lines[#lines+1]=line;line="" end
                    line=line..char
                end
            end
        end
        lines[#lines+1]=line
    end
    return lines
end

-- Returns the text with line breaks and the largest size, up to the original, that fits.
function fit.layout(text,width,height,size)
    if not utf8.len(text) or text=="" then return text,size end
    local _,breaks=text:gsub("\n","")
    for n=size,minimum,-1 do
        local limit=(width-12)/(n*4/3)
        local rows=math.max(1,math.floor(height/(n*lineHeight)))
        if rows==1 and breaks==0 then
            if fit.em(text)<=limit then return text,n end
        else
            local lines=fit.wrap(text,limit)
            if #lines<=rows then return table.concat(lines,"\n"),n end
        end
    end
    if breaks==0 and height<minimum*lineHeight*2 then return text,minimum end
    return table.concat(fit.wrap(text,(width-12)/(minimum*4/3)),"\n"),minimum
end

-- Remember the space reserved for a label. Its current font size is the upper limit.
function fit.track(label,width,height,size)
    size=size or label.Font and label.Font.Size
    if math.type(size)=="integer" or math.type(size)=="float" then
        boxes[label]={width=width,height=height,size=math.floor(size),shown=math.floor(size)}
    end
    return label
end
function fit.set(label,text)
    local box=boxes[label]
    if not box then label:SetText(FText(text)); return end
    if box.text==text then return end
    local output,size=fit.layout(text,box.width,box.height,box.size)
    if size~=box.shown then
        local font=label.Font
        font.Size=size
        label:SetFont(font)
        box.shown=size
    end
    label:SetText(FText(output))
    box.text=text
end
function fit.tracked(label) return boxes[label]~=nil end
return fit
