local _, Audit = ...
-- Match the compact map's blue-grey glass and slim toolbar without loading
-- Polestar or requiring new media. Only the corners sample the round mask.
local Glass={}
do
    local mask="Interface\\CharacterFrame\\TempPortraitAlphaMask"
    local function part(parent,x,y,w,h,layer,order)
        local t=parent:CreateTexture(nil,layer,nil,order)
        t:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
        t:SetSize(w,h)
        return t
    end
    local function tint(self,r,g,b,a)
        if self.r==r and self.g==g and self.b==b and self.a==a then return end
        self.r,self.g,self.b,self.a=r,g,b,a
        for i=1,3 do self[i]:SetColorTexture(r,g,b,a) end
        for i=4,7 do self[i]:SetVertexColor(r,g,b,a) end
    end
    function Glass.round(parent,x,y,w,h,radius,order,layer)
        layer=layer or "BACKGROUND"
        local d=radius
        local s={SetColorTexture=tint}
        s[1]=part(parent,x,y+d,w,h-2*d,layer,order)
        s[2]=part(parent,x+d,y,w-2*d,d,layer,order)
        s[3]=part(parent,x+d,y+h-d,w-2*d,d,layer,order)
        for j=0,1 do
            for i=0,1 do
                local t=part(parent,x+i*(w-d),y+j*(h-d),d,d,layer,order)
                t:SetTexture(mask)
                t:SetTexCoord(i/2,(i+1)/2,j/2,(j+1)/2)
                s[#s+1]=t
            end
        end
        return s
    end
    function Glass.panel(p,w,h,radius)
        local d=radius or 14
        local rim=Glass.round(p,0,0,w,h,d,-8)
        rim:SetColorTexture(0.42,0.57,0.72,0.38)
        local pane=Glass.round(p,1,1,w-2,h-2,d-1,-7)
        pane:SetColorTexture(0.038,0.066,0.112,0.985)
        if pane[1].SetGradient and CreateColor then
            -- Use a white base under the gradient so the client doesn't tint twice.
            pane[1]:SetColorTexture(1,1,1,1)
            pane[1]:SetGradient("VERTICAL",CreateColor(.035,.056,.093,.985),CreateColor(.071,.118,.181,.985))
            for _,i in ipairs({2,4,5}) do
                if i==2 then pane[i]:SetColorTexture(.071,.118,.181,.985)
                else pane[i]:SetVertexColor(.071,.118,.181,.985) end
            end
            pane[3]:SetColorTexture(.035,.056,.093,.985)
            pane[6]:SetVertexColor(.035,.056,.093,.985)
            pane[7]:SetVertexColor(.035,.056,.093,.985)
        end
        part(p,d,0,w-2*d,1,"BACKGROUND",-6):SetColorTexture(.75,.88,1,.21)
    end
    function Glass.label(p,x,y,w,font)
        local f=p:CreateFontString(nil,"OVERLAY",font or "GameFontHighlight")
        f:SetPoint("TOPLEFT",p,"TOPLEFT",x,-y)
        f:SetWidth(w)
        f:SetJustifyH("LEFT")
        f:SetWordWrap(false)
        f:SetShadowColor(0,0,0,.65)
        f:SetShadowOffset(0,-1)
        if font=="GameFontHighlightSmall" or font=="GameFontNormalSmall" then
            f:SetTextColor(.69,.79,.89)
        else f:SetTextColor(.91,.95,1) end
        return f
    end
    function Glass.hover(b,w,h,r)
        Glass.round(b,0,0,w,h,r or 7,0,"HIGHLIGHT"):SetColorTexture(.58,.82,1,.14)
    end
    local function paint(b,enabled)
        local bg,f=b.glassFill,b.glassText
        if b.kind=="tab" and not enabled then
            bg:SetColorTexture(.22,.46,.76,.49)
            f:SetTextColor(.84,.94,1)
        elseif not enabled then
            bg:SetColorTexture(.35,.47,.58,.09)
            f:SetTextColor(.49,.57,.65)
        elseif b.kind=="primary" then
            bg:SetColorTexture(.15,.44,.74,.86)
            f:SetTextColor(.97,.99,1)
        elseif b.kind=="danger" then
            bg:SetColorTexture(.87,.30,.34,.14)
            f:SetTextColor(1,.68,.68)
        elseif b.kind=="tab" or b.kind=="close" then
            bg:SetColorTexture(.50,.70,.88,.055)
            f:SetTextColor(.77,.86,.95)
        else
            bg:SetColorTexture(.47,.65,.84,.16)
            f:SetTextColor(.91,.95,1)
        end
    end
    function Glass.button(p,x,y,w,title,click,kind,height)
        local h=height or 26
        local b=CreateFrame("Button",nil,p)
        b:SetSize(w,h)
        b:SetPoint("TOPLEFT",p,"TOPLEFT",x,-y)
        b.kind=kind
        b.glassFill=Glass.round(b,0,0,w,h,7,-2)
        Glass.hover(b,w,h)
        local f=b:CreateFontString(nil,"OVERLAY",kind=="close" and "GameFontNormalLarge" or
            (h<24 and "GameFontHighlightSmall" or "GameFontHighlight"))
        f:SetPoint("CENTER",b,"CENTER",0,0)
        f:SetWidth(w-6)
        f:SetJustifyH("CENTER")
        f:SetWordWrap(false)
        f:SetShadowColor(0,0,0,.65)
        f:SetShadowOffset(0,-1)
        b.glassText=f
        b:SetFontString(f)
        b:SetText(title)
        b:SetScript("OnEnable",function(self) paint(self,true) end)
        b:SetScript("OnDisable",function(self) paint(self,false) end)
        if click then b:SetScript("OnClick",click) end
        paint(b,true)
        return b
    end
    function Glass.close(p,x,y,click)
        return Glass.button(p,x,y,24,"×",click,"close",24)
    end
    function Glass.fit(p,w,h)
        local scale=math.min(1,(UIParent:GetWidth()-24)/w,(UIParent:GetHeight()-32)/h)
        p:SetScale(math.max(.1,scale))
    end
end
Audit.Glass=Glass
