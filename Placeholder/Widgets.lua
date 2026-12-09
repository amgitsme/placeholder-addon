local _, ns = ...
local CreateScrollBoxListLinearView=ns.Errors.CreateView
local CreateFrame=ns.Errors.CreateFrame
local T,S=ns.Theme,ns.Theme.s
local W={ animations={} };ns.Widgets=W
-- Lay out only present content. ScrollBox uses the same result as the painted row.
function W.Rhythm(row,lines,bar,icon,inset)
 -- The row's own record of what it laid out is reused on every repaint.
 local rhythm=row.rhythm
 if not rhythm or not rhythm.lines then rhythm={lines={}};row.rhythm=rhythm end
 local heights,previous=rhythm.lines,nil
 for i=#heights,1,-1 do heights[i]=nil end
 local text=S.zero
 for _,f in ipairs(lines) do
  local present=f:GetText()~=""
  f:SetShown(present)
  if present then
   local h=f:GetStringHeight();f:SetHeight(h);f:ClearAllPoints()
   if previous then f:SetPoint("TOPLEFT",previous,"BOTTOMLEFT",S.zero,-S.lineGap)
   else f:SetPoint("TOPLEFT",inset or S.pad,-S.rowPad) end
   heights[#heights+1]=h;text=text+h+(previous and S.lineGap or S.zero);previous=f
  end
 end
 local art=icon and icon:IsShown() and icon:GetHeight() or S.zero
 if icon and art>S.zero then
  icon:ClearAllPoints();icon:SetPoint("TOPLEFT",S.pad,-S.rowPad-(text-art)*S.half)
 end
 if bar and bar:IsShown() then
  bar:ClearAllPoints();bar:SetPoint("TOPLEFT",previous,"BOTTOMLEFT",S.pad-(inset or S.pad),-S.textBarGap)
 end
 local h=T.RowHeight(heights,bar and bar:IsShown() and bar:GetHeight() or nil,art)
 -- When art is taller, keep equal padding around both text and art.
 if art>text and previous then
  local first=lines[S.indexBase];first:ClearAllPoints();first:SetPoint("TOPLEFT",inset or S.pad,-S.rowPad-(art-text)*S.half)
  if icon then icon:ClearAllPoints();icon:SetPoint("TOPLEFT",S.pad,-S.rowPad) end
 end
 row:SetHeight(h);rhythm.bar=bar and bar:IsShown() and bar:GetHeight() or nil;rhythm.icon=art
 return h
end
function W.Blocked()
 return InCombatLockdown() or C_ChatInfo.InChatMessagingLockdown()
end
function W.Texture(parent,layer)
 local t=parent:CreateTexture(nil,layer or "ARTWORK")
 t:SetTexture(T.media.white);t:SetSnapToPixelGrid(true);t:SetTexelSnappingBias(S.zero)
 return t
end
-- Only circular art uses a mask. Shape textures are never cropped into quadrants.
function W.Mask(parent,texture)
 local m=parent:CreateMaskTexture();m:SetTexture(T.media.circle,"CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
 m:SetAllPoints(texture);texture:AddMaskTexture(m);return m
end
-- One texture, one alpha silhouette. Radius-specific source corners are preserved
-- by the client's stretched slice mode; anchors resolve in the client, not in Lua.
function W.RoundedPaint(parent,layer,paint,radius,kind)
 local r=radius or S.radius
 local t=W.Texture(parent,layer)
 t:SetTexture(kind=="shadow" and T.media.shadow or string.format(kind=="body"and T.media.body or kind=="ring" and T.media.ring or T.media.rounded,r))
 t:SetTextureSliceMargins(r,r,r,r)
 t:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
 t:SetAllPoints(parent)
 function t:Repaint() paint(self,S.zero,S.full) end
 t:Repaint();return t
end
function W.Gradient(parent,layer,preset)
 local t=W.RoundedPaint(parent,layer,function(tex)
  local a=preset or T.accent;tex:SetGradient("HORIZONTAL",CreateColor(unpack(a[1])),CreateColor(unpack(a[2])))
 end)
 if not preset then T.OnChange(t,function() t:Repaint() end) end
 return t
end
function W.FocusRing(parent)
 local f=CreateFrame("Frame",nil,parent);f:SetAllPoints()
 local ring=W.RoundedPaint(f,"OVERLAY",function(t)
  t:SetGradient("HORIZONTAL",CreateColor(unpack(T.accent[1])),CreateColor(unpack(T.accent[2])))
 end,S.radius,"ring")
 T.OnChange(ring,function() ring:Repaint() end);return f
end
-- All edit boxes share native focus/keyboard behaviour, including pooled rows.
W.fields={}
function W.FocusedField(parent)
 for _,e in ipairs(W.fields)do if e:HasFocus()then
  if not parent then return e end
  local p=e;while p do if p==parent then return e end;p=p:GetParent()end
 end end
end
local function drawn(e)
 if not e:IsVisible()then return false end
 local viewport=e.editViewport
 if viewport then
  local top,bottom=e:GetTop(),e:GetBottom();local vtop,vbottom=viewport:GetTop(),viewport:GetBottom()
  if top and bottom and vtop and vbottom then local centre=(top+bottom)*S.half;if centre>vtop or centre<vbottom then return false end end
 end
 local p=e;while p do if p:GetAlpha()==S.zero then return false end;p=p:GetParent()end
 return true
end
function W.NextField(e)
 if e.nextField and e.nextField(e)then return end
 local fields={};for _,f in ipairs(W.fields)do if drawn(f)then fields[#fields+1]=f end end
 table.sort(fields,function(a,b)
  local ay,by=a:GetTop()or S.zero,b:GetTop()or S.zero
  if math.abs(ay-by)>S.half then return ay>by end
  return (a:GetLeft()or S.zero)<(b:GetLeft()or S.zero)
 end)
 for i,f in ipairs(fields)do if f==e then
  e:ClearFocus();local next=fields[i%#fields+S.indexBase];if next~=e then next:SetFocus()end;return
 end end
 e:ClearFocus()
end
function W.EditField(e)
 ns.Text.Bind(e)
 e:HookScript("OnTextChanged",function(self)self:placeholderRefreshFont()end)
 W.fields[#W.fields+1]=e
 e:EnableMouse(true);e:SetAutoFocus(false);e:SetBlinkSpeed(S.half)
 e:SetTextInsets(S.rowGap,S.rowGap,S.zero,S.zero)
 e.inputRing=W.FocusRing(e);e.inputRing:EnableMouse(false);e.inputRing:Hide()
 e:HookScript("OnEditFocusGained",function(self)
  self.inputRing:Show()
  if ns.UI and ns.UI.frame then ns.UI.frame:EnableKeyboard(false)end
 end)
 e:HookScript("OnEditFocusLost",function(self)
  self.inputRing:Hide()
  -- Resume on the next client frame, after this Escape has finished dispatching.
  ns.Errors.Timer.After(S.zero,function()
   if ns.UI and ns.UI.frame and not W.FocusedField()then ns.UI.frame:EnableKeyboard(true);ns.UI.frame:SetPropagateKeyboardInput(true)end
   -- Leaving a field is player-caused: its redraw skips the change-notice pace.
   if self.flushEdit then ns.UI.playerRefresh=true;local ok,err=pcall(self.flushEdit);ns.UI.playerRefresh=nil;if not ok then error(err,S.zero)end end
  end)
 end)
 e:SetScript("OnEscapePressed",function(self)self:ClearFocus()end)
 e:SetScript("OnTabPressed",W.NextField)
 e:SetScript("OnEnterPressed",W.NextField)
end
-- Copy fields are refreshed from source once the player leaves, never mid-edit.
function W.FieldText(e,text)
 if e:HasFocus()then e.pendingFieldText=text;return end
 e.pendingFieldText=nil
 if e:GetText()~=text then e:SetText(text)end
end
function W.Field(parent,width,kind)
 local e=CreateFrame("EditBox",nil,parent)
 e:SetSize(width,S.buttonH);e:SetFont(T.font.text,T.type.small,"")
 e:SetTextColor(unpack(T.color.text));W.Surface(e,"overlay")
 W.FieldStyle(e,kind,width)
 return e
end
function W.FieldStyle(e,kind,width)
 e.fieldKind=kind or "text"
 e:SetJustifyH(kind=="number" and "RIGHT" or "LEFT")
 if kind=="number" then
  if not W.numberMeasure then W.numberMeasure=W.Label(e,"000000","small");W.numberMeasure:Hide() end
  e:SetWidth(W.numberMeasure:GetStringWidth()+S.rowGap+S.rowGap)
 elseif width then e:SetWidth(width) end
end
function W.CopyField(parent,width,height)
 local view=CreateFrame("Frame",nil,parent)
 view:SetSize(width,height);view:SetClipsChildren(true);view:EnableMouseWheel(true)
 W.Surface(view,"overlay")
 local e=W.Field(view,width)
 e.surfaceFill:Hide();e.surfaceEdge:Hide();e:SetMultiLine(true)
 local measure=W.Label(view,"","small");measure:SetWordWrap(true);measure:SetNonSpaceWrap(true);measure:Hide()
 local shift=S.zero
 local function scroll(offset)
  shift=math.max(S.zero,math.min(offset,e:GetHeight()-view:GetHeight()))
  e:ClearAllPoints();e:SetPoint("TOPLEFT",S.zero,shift)
 end
 function view:Layout(reset)
  local w=self:GetWidth()
  measure:SetWidth(w-S.rowGap-S.rowGap);measure:SetText(e:GetText())
  e:SetSize(w,math.max(self:GetHeight(),measure:GetStringHeight()+S.rowGap+S.rowGap))
  scroll(reset and S.zero or shift)
 end
 e:SetTextInsets(S.rowGap,S.rowGap,S.rowGap,S.rowGap)
 view:SetScript("OnMouseWheel",function(_,delta)scroll(shift-delta*(T.type.small+S.lineGap))end)
 e:SetScript("OnCursorChanged",function(_,_,y,_,line)
  if not e:HasFocus()then return end
  local top=-y
  if top<shift then scroll(top)
  elseif top+line>shift+view:GetHeight()then scroll(top+line-view:GetHeight())end
 end)
 e:HookScript("OnTextChanged",function()view:Layout(not e:HasFocus())end)
 view:Layout(true)
 return e,view
end
function W.PanelHeading(parent,text)
 local title=W.Label(parent,text,"title")
 title:SetPoint("TOPLEFT",S.pad,-S.rowGap)
 parent.panelHeading=title
 return title
end
function W.Surface(parent,depth,shadow,radius)
 parent.surfaceRequest=depth
 depth=depth or "raised"
 -- A surface nested in another surface advances one semantic level.
 local ancestor=parent:GetParent()
 while ancestor and not ancestor.surfaceDepth do ancestor=ancestor:GetParent()end
 if ancestor and depth=="base"then depth="raised"end
 if ancestor and ancestor.surfaceDepth~="base" then
  if ancestor.surfaceDepth=="raised" then depth="overlay"else depth="inset"end
 end
 parent.surfaceDepth=depth
 if shadow then
  local shade=W.RoundedPaint(parent,"BACKGROUND",function(t)
   t:SetVertexColor(unpack(parent.popupRaised and T.popup.shadow or T.color.shadow))
  end,S.radius+S.shadow,"shadow")
  shade:ClearAllPoints();shade:SetPoint("TOPLEFT",-S.shadow,S.shadow);shade:SetPoint("BOTTOMRIGHT",S.shadow,-S.shadow)
  parent.surfaceShadow=shade
 end
 local bg=W.RoundedPaint(parent,"BACKGROUND",function(t)
  t:SetVertexColor(unpack(parent.popupRaised and T.popup.fill[T.preset] or T.color[parent.surfaceDepth]))
 end,radius,depth=="base"and "body"or nil)
 local edge=W.RoundedPaint(parent,"BORDER",function(t)
  t:SetVertexColor(unpack(parent.popupRaised and T.accent[2] or T.color.line))
 end,radius or S.radius,"ring")
 parent.surfaceFill=bg;parent.surfaceEdge=edge
 -- One token controls the soft raised lip; keep its geometry in the shared painter.
 if depth~="base"then
  local lip=W.RoundedPaint(parent,"BORDER",function(t)t:SetGradient("VERTICAL",CreateColor(T.surface.highlight[1],T.surface.highlight[2],T.surface.highlight[3],S.zero),CreateColor(unpack(T.surface.highlight)))end,radius or S.radius,"ring")
  parent.surfaceHighlight=lip
 end
 return bg
end
local function paintPopup(frame)
 local raised=frame.popupRaised
 frame.surfaceFill:Repaint()
 frame.surfaceEdge:Repaint()
 frame.surfaceShadow:Repaint()
 frame.surfaceShadow:SetShown(raised)
 if frame.popupOnly then frame.surfaceFill:SetShown(raised);frame.surfaceEdge:SetShown(raised)end
 if frame.surfaceHighlight then frame.surfaceHighlight:SetShown(not raised and not frame.popupOnly)end
 if frame.popupCover then frame.popupCover:SetVertexColor(unpack(T.popup.fill[T.preset]))end
end
-- Existing in-page editors and confirmations can raise their surface in place.
function W.SetPopupRaised(frame,raised)
 if frame.popupRaised==raised then return end
 frame.popupRaised=raised;paintPopup(frame)
end
function W.PopupSurface(frame,restingDepth,coverCorners)
 frame.popupRaised=restingDepth==nil
 frame.popupOnly=restingDepth==false
 if coverCorners then
  frame.popupCover=W.Texture(frame,"BACKGROUND")
  frame.popupCover:SetAllPoints(frame)
 end
 local fill=W.Surface(frame,restingDepth or (coverCorners and "raised" or "overlay"),true)
 frame.surfaceShadow:SetDrawLayer("BACKGROUND",-1)
 T.OnChange(fill,function()paintPopup(frame)end)
 return frame.popupCover or fill
end
-- Reparenting a completed panel must also re-evaluate its existing surfaces.
-- Repaint the existing textures; never recreate a focused control subtree.
function W.ReflowSurfaces(frame)
 if frame.surfaceFill then
  local depth=frame.surfaceRequest or frame.surfaceDepth
  local ancestor=frame:GetParent();while ancestor and not ancestor.surfaceDepth do ancestor=ancestor:GetParent()end
  if ancestor and depth=="base"then depth="raised"end
  if ancestor and ancestor.surfaceDepth~="base"then depth=ancestor.surfaceDepth=="raised"and "overlay"or "inset"end
  frame.surfaceDepth=depth;frame.surfaceFill:Repaint()
 end
 for _,child in ipairs({frame:GetChildren()})do W.ReflowSurfaces(child)end
end
function W.Symbol(parent,key,size)
 local icon=W.Texture(parent);icon:SetTexture(string.format(T.media.symbol,key));icon:SetSize(size or S.iconSmall,size or S.iconSmall)
 icon.symbol=key;icon:SetVertexColor(unpack(T.color.dim));return icon
end
function W.Chevron(button,corner)
 local icon=W.Symbol(button,"chevron");button.chevron=icon
 if corner then icon:SetPoint("TOPRIGHT",-S.pad,-S.rowPad)else icon:SetPoint("RIGHT",-S.rowPad,S.zero)end
 local function paint()icon:SetVertexColor(unpack(button.hovered and T.accent[2]or T.color.dim))end
 T.OnChange(icon,paint)
 button:HookScript("OnEnter",function()button.hovered=true;paint()end)
 button:HookScript("OnLeave",function()button.hovered=false;paint()end)
 return icon
end
function W.Label(parent,text,kind,dim)
 local f=ns.Text.Bind(parent:CreateFontString(nil,"OVERLAY"));kind=kind or "body"
 f:SetFont((kind=="hero" or kind=="title") and T.font.display or T.font.text,T.type[kind],"")
 f:SetSpacing(math.max(S.lineGap,T.type[kind]*S.lineSpacing));f:SetTextColor(unpack(dim and T.color.dim or T.color.text));f:SetJustifyH("LEFT");f:SetText(text or "")
 return f
end
-- Hints are regions of the EditBox itself, above its surface, just like search.
function W.Hint(field,text)
 local hint=W.Label(field,text,"small",true);hint:SetPoint("LEFT",S.rowGap,S.zero)
 hint:SetWidth(field:GetWidth()-S.rowGap-S.rowGap);hint:SetWordWrap(false)
 field:HookScript("OnSizeChanged",function(self)hint:SetWidth(math.max(S.pixel,self:GetWidth()-S.rowGap-S.rowGap))end)
 field:HookScript("OnTextChanged",function(self) hint:SetShown(self:GetText()=="") end)
 hint:SetShown(field:GetText()=="");return hint
end
function W.Icon(parent,atlas,size)
 local t=W.Texture(parent);t:SetSize(size or S.navIcon,size or S.navIcon);t:SetAtlas(atlas);return t
end
-- White alpha art stays tintable; the hook paints existing regions on preset changes.
function W.Logo(parent,asset,size,dim)
 local t=W.Texture(parent);t:SetTexture(asset);t:SetSize(size,size)
 T.OnChange(t,function() t:SetVertexColor(unpack(dim and T.color.dim or T.accent[1])) end)
 return t
end
-- The transparent canvas and recorded aspect are shared by body and cursor.
function W.Wordmark(parent,asset,height)
 local t=W.Logo(parent,asset,height)
 t:SetSize(height*T.media.logo.aspect,height)
 return t
end
function W.CursorBlink(cursor)
 if W.reduceMotion or W.Blocked() or not cursor:IsVisible() then
  if cursor.blink then cursor.blink:Stop() end
  return false
 end
 local g=cursor.blink
 if g and g:IsPlaying() then return true end
 if not g then
  g=cursor:CreateAnimationGroup();cursor.blink=g
  local on=g:CreateAnimation("Alpha");on:SetOrder(S.indexBase);on:SetFromAlpha(S.full);on:SetToAlpha(S.full);on:SetDuration(T.motion.cursorOn)
  local off=g:CreateAnimation("Alpha");off:SetOrder(S.indexBase+S.indexBase);off:SetFromAlpha(S.zero);off:SetToAlpha(S.zero);off:SetDuration(T.motion.cursorOff)
  g:SetLooping("REPEAT")
  g:SetScript("OnStop",function() W.animations[g]=nil;g:SetScript("OnUpdate",nil);cursor:SetAlpha(S.full) end)
 end
 -- Guard only while visible/playing, so messaging lockdown needs no transport change.
 g:SetScript("OnUpdate",function() if ns.Errors.measuring then ns.Errors.Label("OnUpdate text cursor blink")end;if W.reduceMotion or W.Blocked() or not cursor:IsVisible() then g:Stop() end end)
 W.animations[g]=cursor;g:Play();return true
end
function W.Tip(frame,text)
 frame:EnableMouse(true)
 frame:SetScript("OnEnter",function() GameTooltip:SetOwner(frame,"ANCHOR_RIGHT");GameTooltip:SetText(type(text)=="function" and text() or text);GameTooltip:Show() end)
 frame:SetScript("OnLeave",function() GameTooltip:Hide() end)
end
function W.Animate(frame,kind,dx,dy,done,outgoing,moveOnly)
 if W.reduceMotion or W.Blocked() or not frame:IsVisible() then if done then done() end;return false end
 local group=frame.phAnimation
 if group then group:Stop() else
  group=frame:CreateAnimationGroup();frame.phAnimation=group
  group.fade=group:CreateAnimation("Alpha");group.move=group:CreateAnimation("Translation")
 end
 local anchors={}
 for i=1,frame:GetNumPoints() do anchors[i]={frame:GetPoint(i)} end
 local function anchor(shiftX,shiftY)
  frame:ClearAllPoints()
  for _,p in ipairs(anchors) do frame:SetPoint(p[1],p[2],p[3],p[4]+shiftX,p[5]+shiftY) end
 end
 dx,dy=dx or S.zero,dy or S.zero
 if not outgoing then anchor(dx,dy) end
 local fade=group.fade;fade:SetFromAlpha((moveOnly or outgoing) and S.full or kind=="hover" and S.hover or S.zero);fade:SetToAlpha(outgoing and S.zero or S.full)
 fade:SetDuration(T.motion[kind]);fade:SetSmoothing(T.motion[kind.."Ease"] or T.motion.pageEase)
 local move=group.move;move:SetOffset(outgoing and dx or -dx,outgoing and dy or -dy);move:SetDuration(T.motion[kind]);move:SetSmoothing(T.motion[kind.."Ease"] or T.motion.pageEase)
 local function settle() W.animations[group]=nil;anchor(S.zero,S.zero);frame:SetAlpha(S.full) end
 group:SetScript("OnFinished",function() settle();if done then done() end end)
 group:SetScript("OnStop",settle)
 W.animations[group]=frame;group:Play();return true
end
function W.StopAnimations()
 local all={};for g in pairs(W.animations) do all[#all+1]=g end
 for _,g in ipairs(all) do g:Stop() end
end
function W.Pulse(frame)
 if W.reduceMotion then return end
 if W.Blocked() or not frame:IsVisible() then return false end
 local g=frame.pulse
 if g and g:IsPlaying() then return true end
 if not g then
  g=frame:CreateAnimationGroup();frame.pulse=g
  local a=g:CreateAnimation("Alpha");a:SetFromAlpha(S.faint);a:SetToAlpha(S.full);a:SetDuration(T.motion.pulse);a:SetSmoothing(T.motion.pulseEase)
  g:SetLooping("BOUNCE");g:SetScript("OnStop",function() W.animations[g]=nil;frame:SetAlpha(S.full) end)
 end
 W.animations[g]=frame;g:Play();return true
end
function W.Button(parent,text,fn,primary)
 local b=CreateFrame("Button",nil,parent);b:SetSize(S.buttonW,S.buttonH);W.Surface(b,"overlay")
 b.primary=not not primary
 if primary then b.wash=W.Gradient(b,"ARTWORK") end
 b.label=W.Label(b,text,"small");b.label:SetPoint("CENTER")
 if primary then T.OnChange(b,function() b.label:SetTextColor(unpack(T.OnAccent())) end) end
 b:SetScript("OnClick",fn)
 b:HookScript("OnEnter",function() b.hovered=true;b.surfaceEdge:SetVertexColor(unpack(T.accent[2])) end)
 b:HookScript("OnLeave",function() b.hovered=false;b.surfaceEdge:SetVertexColor(unpack(T.color.line));b:SetAlpha(S.full) end)
 b:SetScript("OnMouseDown",function() b:SetAlpha(S.press) end)
 b:SetScript("OnMouseUp",function() b:SetAlpha(S.full) end)
 return b
end
function W.Chip(parent,value,label,flat)
 local f=CreateFrame("Frame",nil,parent);f:SetSize(S.chipW,S.chipH);if not flat then W.Surface(f,"raised",true)end
 f.value=W.Label(f,value,"title");f.value:SetWidth(S.chipW-S.pad-S.pad)
 f.label=W.Label(f,label,"caps",true);f.label:SetWidth(S.chipW-S.pad-S.pad)
 function f:Layout()
  local height=self.value:GetStringHeight()+S.lineGap+self.label:GetStringHeight()
  self.value:ClearAllPoints();self.value:SetPoint("TOPLEFT",S.pad,-(self:GetHeight()-height)*S.half)
  self.label:ClearAllPoints();self.label:SetPoint("TOPLEFT",self.value,"BOTTOMLEFT",S.zero,-S.lineGap)
 end
 f:Layout();return f
end
function W.Toggle(parent,label,get,set)
 local b=CreateFrame("Button",nil,parent);b:SetSize(S.toggleW,S.buttonH);b.controlKind="switch"
 local track=CreateFrame("Frame",nil,b);track:SetSize(S.hitMin+S.grid,S.inset-S.grid);track:SetPoint("LEFT")
 local fill=W.RoundedPaint(track,"ARTWORK",function(t)t:SetVertexColor(unpack(b.checked and T.accent[2] or T.color.dim))end,S.radius)
 local knob=W.RoundedPaint(track,"OVERLAY",function(t)t:SetVertexColor(unpack(T.color.base))end,S.radius)
 knob:ClearAllPoints();knob:SetSize(S.bodyKnob,S.bodyKnob)
 b.knob,b.track=knob,fill
 b.label=W.Label(b,label,"small");b.label:SetPoint("LEFT",track,"RIGHT",S.rowGap,S.zero)
 function b:Refresh()
  self.checked=not not get()
  fill:Repaint()
  knob:ClearAllPoints();knob:SetPoint(self.checked and "RIGHT" or "LEFT",track,self.checked and "RIGHT" or "LEFT",self.checked and -S.grid or S.grid,S.zero)
 end
 b:SetScript("OnClick",function()if set then set(not get());b:Refresh()end end)
 T.OnChange(b,function()b:Refresh()end);return b
end
function W.FilterChip(parent,label,get,set)
 local b=W.Button(parent,label,function() set(not get()) end);b:SetWidth(S.chipW)
 local active=W.FocusRing(b)
 function b:Refresh() if get() then active:Show() else active:Hide() end;self.label:SetTextColor(unpack(get() and T.accent[2] or T.color.dim)) end
 T.OnChange(b,function() b:Refresh() end);return b
end
function W.Slider(parent,get,set)
 local slider=CreateFrame("Slider",nil,parent);slider:SetSize(S.sliderW,S.sliderH);slider:SetOrientation("HORIZONTAL")
 local track=W.RoundedPaint(slider,"BACKGROUND",function(t) t:SetVertexColor(unpack(T.color.overlay)) end,S.grid*S.half)
 track:ClearAllPoints();track:SetPoint("LEFT");track:SetPoint("RIGHT");track:SetHeight(S.grid)
 slider:SetThumbTexture(T.media.white);local thumb=slider:GetThumbTexture();thumb:SetSize(S.pad,S.inset);W.Mask(slider,thumb,true)
 local value=W.Label(parent,"","small",true);value:SetPoint("LEFT",slider,"RIGHT",S.pad,S.zero)
 slider:SetMinMaxValues(S.scaleMin,S.scaleMax);slider:SetValueStep(S.scaleStep);slider:SetObeyStepOnDrag(true)
 slider:SetScript("OnValueChanged",function(_,v) value:SetText(string.format("%.2f×",v));set(v) end)
 T.OnChange(slider,function() thumb:SetVertexColor(unpack(T.accent[2])) end)
 slider:SetValue(get());slider.valueLabel=value;return slider
end
function W.Segmented(parent,choices,get,set,width)
 local f=CreateFrame("Frame",nil,parent);f.buttons={};f:SetSize((width or S.buttonW)*#choices+S.segmentGap*(#choices-S.indexBase),S.buttonH)
 for i,v in ipairs(choices) do
  local b=W.Button(f,v:gsub("^%l",string.upper),function()set(v);f:Refresh()end)
  b:SetWidth(width or S.buttonW);b:SetPoint("LEFT",(i-S.indexBase)*((width or S.buttonW)+S.segmentGap),S.zero);f.buttons[v]=b
  b.controlKind="segment";b.selection=W.RoundedPaint(b,"ARTWORK",function(t)t:SetVertexColor(unpack(T.color.selection))end);b.selection:Hide()
 end
 function f:Refresh()for v,b in pairs(self.buttons)do
  local selected=v==get();b.selection:SetShown(selected);b.label:SetTextColor(unpack(selected and T.color.text or T.color.dim))
 end end
 T.OnChange(f,function()f:Refresh()end);return f
end
function W.MenuChoice(parent,options,get,set,width,columns)
 local menu=CreateFrame("Frame",nil,parent)
 local control=W.Button(parent,"",function()menu:SetShown(not menu:IsShown())end)
 control:SetWidth(width)
 control.label:ClearAllPoints();control.label:SetPoint("LEFT",S.rowPad,S.zero)
 control.label:SetWidth(width-S.rowPad-S.rowPad-S.navIcon)
 control.label:SetJustifyH("LEFT");control.label:SetWordWrap(false);control.label:SetMaxLines(S.indexBase)
 local arrow=W.Chevron(control);arrow:ClearAllPoints();arrow:SetPoint("RIGHT",-S.rowPad,S.zero);arrow:SetRotation(-math.pi*S.half)
 control.menu=menu;control.buttons={}
 columns=columns or S.indexBase
 menu:SetPoint("TOPLEFT",control,"BOTTOMLEFT",S.zero,-S.rowGap)
 menu:SetSize(columns*(width+S.rowGap)+S.rowGap,math.ceil(#options/columns)*(S.buttonH+S.rowGap)+S.rowGap)
 menu:SetFrameStrata("DIALOG");W.PopupSurface(menu)
 function control:Refresh()
  local value=get()
  for _,option in ipairs(options)do
   if value==option.value then self.label:SetText(option.label);return end
  end
 end
 for i,option in ipairs(options)do
  local button=W.Button(menu,option.label,function()menu:Hide();set(option.value);control:Refresh()end)
  button:SetWidth(width)
  local index=i-S.indexBase
  button:SetPoint("TOPLEFT",S.rowGap+index%columns*(width+S.rowGap),-S.rowGap-math.floor(index/columns)*(S.buttonH+S.rowGap))
  control.buttons[option.value]=button
 end
 parent:HookScript("OnHide",function()menu:Hide()end)
 menu:Hide();control:Refresh()
 return control
end
function W.Section(parent,title,sub)
 local f=CreateFrame("Frame",nil,parent);f:SetSize(S.contentW,S.section)
 W.Label(f,title,"title"):SetPoint("TOPLEFT")
 if sub then W.Label(f,sub,"small",true):SetPoint("TOPRIGHT") end
 return f
end
function W.Empty(parent,headline,line,button,fn,logo)
 local f=CreateFrame("Frame",nil,parent);f:SetAllPoints();W.Surface(f,"raised",true)
 local icon=logo and W.Logo(f,T.media.logo.glyph128,S.emptyIcon,true) or W.Icon(f,T.icon.empty,S.emptyIcon);icon:SetDesaturated(true);icon:SetVertexColor(unpack(T.color.dim));f.icon=icon
 local h=W.Label(f,headline,"title")
 local p=W.Label(f,line,"body",true)
 local action=button and W.Button(f,button,fn,true)
 local function measure(width,size)
  local inner=math.max(S.hitMin,width-S.pad-S.pad)
  h:SetWidth(inner);p:SetWidth(inner)
  h:SetWordWrap(true);p:SetWordWrap(true)
  return size+S.lineGap+h:GetStringHeight()+S.lineGap+p:GetStringHeight()+
   (action and action:IsShown() and S.rowGap+S.buttonH or S.zero)
 end
 function f:FitHeight(width)
  return S.rowGap+measure(width,S.badge)+S.rowGap
 end
 local function layout()
  local size=f:GetHeight()<S.compactThreshold and S.badge or S.emptyIcon
  icon:SetSize(size,size);icon:ClearAllPoints()
  h:ClearAllPoints();p:ClearAllPoints()
  measure(f:GetWidth(),size)
  h:SetJustifyH("CENTER");p:SetJustifyH("CENTER")
  icon:SetPoint("TOP",S.zero,-S.rowGap)
  h:SetPoint("TOP",icon,"BOTTOM",S.zero,-S.lineGap)
  p:SetPoint("TOP",h,"BOTTOM",S.zero,-S.lineGap)
  h:SetHeight(h:GetStringHeight());p:SetHeight(p:GetStringHeight())
  if action then action:ClearAllPoints();action:SetPoint("TOP",p,"BOTTOM",S.zero,-S.rowGap) end
 end
 f:HookScript("OnSizeChanged",layout);layout()
 f.headline=h;f.copy=p;f.button=action;f.Layout=layout;return f
end
function W.SetClassIcon(texture,class)
 local coords=CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
 if coords then texture:SetTexture(T.media.classes);texture:SetTexCoord(unpack(coords)) else texture:SetAtlas(T.icon.members) end
end
function W.ClassIcon(parent,class,size)
 local t=W.Texture(parent);t:SetSize(size or S.icon,size or S.icon);W.SetClassIcon(t,class)
 W.Mask(parent,t,true);return t
end
function W.Member(parent)
 local b=CreateFrame("Button",nil,parent);b:SetSize(S.cardW,S.memberCard)
 W.Surface(b,"raised",true)
 b.edge=W.Texture(b);b.edge:SetPoint("TOPLEFT",S.zero,-S.radius);b.edge:SetPoint("BOTTOMLEFT",S.zero,S.radius);b.edge:SetWidth(S.edge)
 b.icon=W.ClassIcon(b,"WARRIOR",S.icon)
 b.name=W.Label(b,"","body");b.name.gameName=true
 b.badge=CreateFrame("Frame",nil,b);b.badge:SetSize(S.badge,S.badge);b.badge:SetPoint("TOPRIGHT",-S.gap,-S.rowPad)
 W.Surface(b.badge,"overlay");b.level=W.Label(b.badge,"","caps");b.level:SetPoint("CENTER")
 b.seen=W.Label(b,"","small",true);b.version=W.Label(b,"","caps",true)
 local labels={b.name,b.seen,b.version}
 for _,label in ipairs(labels)do label:SetWordWrap(false);label:SetMaxLines(S.indexBase)end
 local measure=W.Label(b,"","body");measure:Hide()
 local inset=S.pad+S.icon+S.gap
 b.addonMark=W.Symbol(b,"check",S.iconSmall)
 b.addonMark:SetPoint("RIGHT",-S.gap,S.zero);b.addonMark:Hide()
 T.OnChange(b.addonMark,function()b.addonMark:SetVertexColor(unpack(T.accent[2]))end)
 b.dot=CreateFrame("Frame",nil,b);b.dot:SetSize(S.dot,S.dot);b.dot:SetPoint("BOTTOMRIGHT",-S.pad,S.pad)
 local dot=W.Texture(b.dot);dot:SetAllPoints();dot:SetVertexColor(unpack(T.color.online));W.Mask(b.dot,dot,true)
 b:SetScript("OnHide",function() if b.dot.pulse then b.dot.pulse:Stop() end end)
 b:SetScript("OnShow",function() if b.member and b.member.online then W.Pulse(b.dot) end end)
 function b:Refresh(member)
  self.member=member
  self.edge:SetVertexColor(unpack(T.Class(member.class)));self.name:SetTextColor(unpack(T.Class(member.class)))
  W.Tip(self,member.name..(member.addon and ("\nWith addon · v"..member.addon) or member.hasAddon and "\nWith addon" or ""))
  W.SetClassIcon(self.icon,member.class)
  self.level:SetText(member.level or "");self.badge:SetShown(member.level~=nil)
  local rank=member.rank and member.rank~="" and member.rank or ns.Model.ClassName(member.class)
  local copy={member.name,member.online and "Online now" or ns.Model.Relative(member.seen),
   member.addon and ("v"..member.addon..(member.older and " · Update" or "")) or rank}
  for i,label in ipairs(labels)do
   local right=i==#labels and (S.pad+S.dot+S.gap) or (S.badge+S.gap+S.grid)
   label:SetWidth(self:GetWidth()-inset-right)
   label:SetText(copy[i])
   if ns.ProfessionView and label:GetStringWidth()>label:GetWidth()then
    ns.ProfessionView.WordText(label,measure,copy[i],S.profNameLines)
   end
  end
  self.addonMark:SetShown(member.addon~=nil or member.hasAddon==true)
  if not member.online and self.dot.pulse then self.dot.pulse:Stop()end
  self.dot:SetShown(member.online);if member.online then W.Pulse(self.dot)end
  W.Rhythm(self,labels,nil,self.icon,inset)
 end
 b:SetScript("OnClick",function(self)ns.UI.OpenMember(self.member)end)
 return b
end
function W.Drawer(parent)
 local f=CreateFrame("Frame",nil,parent);ns.Layout.ContentOverlay(f,S.drawerW);f:SetFrameStrata("DIALOG");W.PopupSurface(f)
 f.close=W.Button(f,"Close",function() f:Hide() end)
 f.icon=W.ClassIcon(f,"WARRIOR",S.emptyIcon);f.icon:SetPoint("TOPLEFT",S.inset,-S.inset)
 f.name=W.Label(f,"","title");f.name.gameName=true;f.name:SetPoint("TOPLEFT",f.icon,"BOTTOMLEFT",S.zero,-S.lineGap)
 f.facts=W.Label(f,"","body",true);f.facts:SetPoint("TOPLEFT",f.name,"BOTTOMLEFT",S.zero,-S.lineGap)
 f.more=W.Label(f,"No professions shared yet","small",true)
 f:Hide();return f
end
-- Client ScrollBox owns and recycles the element frames. Grid elements contain one row of cards.
function W.NativeList(host,extent)
 local box=CreateFrame("Frame",nil,host,"WowScrollBoxList")
 box:SetClipsChildren(true);box:SetPoint("TOPLEFT");box:SetPoint("BOTTOMRIGHT",-S.pad,S.zero)
 local bar=CreateFrame("EventFrame",nil,host,"MinimalScrollBar")
 bar:SetWidth(S.scrollbar);bar:SetPoint("TOPRIGHT");bar:SetPoint("BOTTOMRIGHT")
 local view=CreateScrollBoxListLinearView();view:SetElementExtent(extent)
 host.box,host.scrollBar=box,bar
 W.lists[#W.lists+1]=host
 -- Released: the client's provider holds no rows; the scroll place is kept.
 function host:Release()
  if self.listReleased or not self.scrollRows then return end
  self.listReleased=true;self.heldScroll=bar:GetScrollPercentage()
  self.rows=nil;self.snapshot=nil
  box:SetDataProvider(CreateDataProvider({}),false)
  for _,row in pairs(self.liveRows or W.noRows)do W.Unbind(row)end
 end
 return box,bar,view
end
-- Native ScrollBox adapter for pooled list views. Snapshot measured prefixes
-- before rebinding so insertions and reorders can preserve the visible record.
function W.ScrollProvider(host,rows,subject,identity,extent)
 local box,bar=host.box,host.scrollBar
 local previous=host.scrollRows
 local same=previous and previous.subject==subject
 local oldIndex,anchor=S.indexBase
 if same then
  local offset=(host.heldScroll or bar:GetScrollPercentage())*math.max(S.zero,previous.total-previous.height)
  for i=S.officerSecond,#previous.ids do
   if previous.starts[i]>offset+S.half then break end
   oldIndex=i
  end
  anchor=previous.ids[oldIndex]
 end
 local released=host.listReleased;host.listReleased=nil;host.heldScroll=nil
 local starts,ids,total,target={},{},S.zero,nil
 for i,row in ipairs(rows)do
  starts[i]=total;ids[i]=identity(row,i)
  if anchor~=nil and identity(row,i,anchor)==anchor then target=i end
  total=total+extent(row,i)
 end
 host.scrollRows={starts=starts,ids=ids,total=total,subject=subject,height=host:GetHeight()}
 host.contentExtent=total;host.scrollViewport=host:GetHeight()
 box:SetDataProvider(CreateDataProvider(rows),same==true)
 if same and target and (released and target>S.indexBase or target~=oldIndex or starts[target]~=previous.starts[oldIndex]) then box:ScrollToElementDataIndex(target) end
 bar:SetShown(total>host.scrollViewport+S.pixel)
end
function W.RowIdentity(row,index)
 return row.id or row.key or row.recipeId or row.itemId or row.line or row.tab or row.name or row.title or index
end

W.lists={};W.noRows={}
-- The one field a row's handlers read the row's current record from.
W.recordFields={"record","entry","member","data"}
function W.Unbind(row)
 if not row then return end
 for _,key in ipairs(W.recordFields)do if row[key]~=nil then row[key]=nil end end
end
function W.ReleaseLists(root)
 for _,list in ipairs(W.lists)do
  local p=list
  while p and p~=root do p=p:GetParent()end
  if p then list:Release()end
 end
end
-- Variable-height list with discrete scrolling. The slider, wheel and arrows
-- all select the same first row, so the viewport cannot slice a record.
function W.WholeList(parent,build,bind,identity,fixedExtent)
 local list=CreateFrame("Frame",nil,parent)
 list.fixedExtent=fixedExtent
 local box=CreateFrame("Frame",nil,list);box:SetPoint("TOPLEFT");box:SetPoint("BOTTOMRIGHT")
 box:SetClipsChildren(true)
 local bar=CreateFrame("Frame",nil,list);bar:SetPoint("TOPRIGHT");bar:SetPoint("BOTTOMRIGHT");bar:SetWidth(S.hitMin)
 local slider=CreateFrame("Slider",nil,bar)
 slider:SetPoint("TOPLEFT",S.grid,-S.hitMin);slider:SetPoint("BOTTOMRIGHT",-S.grid,S.hitMin)
 slider:SetOrientation("VERTICAL");slider:SetValueStep(S.indexBase);slider:SetObeyStepOnDrag(true)
 W.RoundedPaint(slider,"BACKGROUND",function(t)t:SetVertexColor(unpack(T.color.inset))end)
 slider:SetThumbTexture(T.media.white);local thumb=slider:GetThumbTexture()
 thumb:SetSize(S.scrollbar,S.inset);thumb:SetVertexColor(unpack(T.color.dim))
 local measure
 if not fixedExtent then measure=build(list);measure:Hide()end
 local up=W.Button(bar,"",function()list:ScrollBy(-1)end)
 local down=W.Button(bar,"",function()list:ScrollBy(1)end)
 for _,control in ipairs({up,down})do control:SetSize(S.hitMin,S.hitMin)end
 up:SetPoint("TOPRIGHT");down:SetPoint("BOTTOMRIGHT")
 local upIcon=W.Symbol(up,"chevron");upIcon:SetPoint("CENTER");upIcon:SetRotation(math.pi*S.half)
 local downIcon=W.Symbol(down,"chevron");downIcon:SetPoint("CENTER");downIcon:SetRotation(-math.pi*S.half)
 list.box=box;list.scrollBar=bar;list.slider=slider;list.up=up;list.down=down
 box.pool={};box.created=S.zero;list.liveRows={};list.first=S.indexBase;list.rows=W.noRows;list.heights={}
 W.lists[#W.lists+1]=list
 -- A released list is an empty list: no rows, no snapshot, every pooled row
 -- hidden with no record. Its place (subject, anchor) is kept for the next fill.
 function list:Release()
  self.rows=W.noRows;self.snapshot=nil;self.released=true
  for i=#self.heights,1,-1 do self.heights[i]=nil end
  for _,frame in ipairs(box.pool)do frame:Hide();W.Unbind(frame.row)end
  W.Unbind(measure)
 end
 function list:Render()
  local first=self.rows[self.first]
  self.anchor=first and identity(first,self.first)
  local y=S.zero
  local slot=S.indexBase
  for i=self.first,#self.rows do
   local height=self.heights[i]
   if y+height-(self.endGap or S.zero)>self:GetHeight()+S.half then break end
   local frame=box.pool[slot]
   if not frame then
    frame=CreateFrame("Frame",nil,box)
    local row=build(frame);row:SetPoint("TOPLEFT")
    frame.row=row;box.pool[slot]=frame;self.liveRows[slot]=row
    box.created=box.created+S.indexBase
   end
   frame:ClearAllPoints();frame:SetPoint("TOPLEFT",box,"TOPLEFT",S.zero,-y);frame:SetSize(self.rowWidth,height)
   frame:Show();frame.row:SetWidth(self.rowWidth);bind(frame.row,self.rows[i],self.snapshot)
   y=y+height;slot=slot+1
  end
  for i=slot,#box.pool do box.pool[i]:Hide()end
 end
 function list:ScrollTo(index)
  if self.released then return end -- nothing to scroll; the place is kept for the next fill
  local first=math.max(1,math.min(self.lastStart or 1,math.floor(index+S.half)))
  if self.first==first then return end
  local field=W.FocusedField(self);if field then field:ClearFocus()end
  self.first=first;box.scrollIndex=first;slider:SetValue(first);self:Render()
 end
 function list:ScrollBy(delta)self:ScrollTo(self.first+delta)end
 function box:ScrollToElementDataIndex(index)list:ScrollTo(index)end
 function box:ViewportCapacity()return #self.pool end
 box.ScrollToIndex=box.ScrollToElementDataIndex
 slider:SetScript("OnValueChanged",function(_,value)if not list.settingSlider then list:ScrollTo(value)end end)
 list:EnableMouseWheel(true);list:SetScript("OnMouseWheel",function(_,delta)list:ScrollBy(-delta)end)
 function list:Measure(width,heights)
  if measure then measure:SetWidth(math.max(S.hitMin,width))end
  local total=S.zero
  for i,row in ipairs(self.rows)do
   local height=self.fixedExtent or bind(measure,row,self.snapshot)
   if heights then heights[i]=height end
   total=total+height
  end
  return total
 end
 function list:Refresh(rows,snapshot,subject)
  if W.FocusedField(self)then return end
  if self.released and rows==W.noRows then return end
  self.released=nil
  local keep=self.subject==subject
  local anchor=keep and self.anchor
  self.rows,self.snapshot,self.subject=rows,snapshot,subject
  local target=keep and self.first or 1
  if anchor then for i,row in ipairs(rows)do if identity(row,i,anchor)==anchor then target=i;break end end end
  local w,h=self:GetWidth(),self:GetHeight()
  self.measuredWidth,self.measuredHeight=w,h
  local arrows=h>=S.hitMin+S.hitMin+S.rowGap
  up:SetShown(arrows);down:SetShown(arrows)
  local endPad=arrows and S.hitMin or S.grid
  slider:ClearAllPoints()
  slider:SetPoint("TOPLEFT",S.grid,-endPad);slider:SetPoint("BOTTOMRIGHT",-S.grid,endPad)
  local total=self:Measure(w,self.heights)
  local limit=h+(self.endGap or S.zero)+S.half
  local overflow=total>limit
  self.rowWidth=w-(overflow and S.hitMin+S.rowGap or S.zero)
  if overflow then total=self:Measure(self.rowWidth,self.heights)end
  self.lastStart=S.indexBase
  if overflow then
   local used=S.zero
   for i=#rows,1,-1 do
    if used+self.heights[i]>limit then break end
    used=used+self.heights[i];self.lastStart=i
   end
  end
  self.contentExtent=math.max(S.zero,total-(self.endGap or S.zero));self.scrollViewport=h
  bar:SetShown(overflow)
  self.first=math.max(1,math.min(target,self.lastStart));box.scrollIndex=self.first
  self.settingSlider=true
  slider:SetMinMaxValues(S.indexBase,math.max(S.officerSecond,self.lastStart));slider:SetValue(self.first)
  self.settingSlider=nil
  self:Render()
  if self.OnRowsSized then self:OnRowsSized()end
 end
 function list:Resize(w,h)
  if self.measuredWidth==w and self.measuredHeight==h then return end
  self:SetSize(w,h)
  if self.released then self.measuredWidth,self.measuredHeight=nil,nil;return end
  self:Refresh(self.rows,self.snapshot,self.subject)
 end
 return list
end

-- A compact table shares its header and row column boundaries. Bindings may
-- attach controls to a cell and return a fuller tooltip for the row.
function W.Table(parent,title,columns,weights,bind)
 local panel=CreateFrame("Frame",nil,parent);W.Surface(panel,"raised")
 local heading=W.Label(panel,title,"title");heading:SetPoint("TOPLEFT",S.rowPad,-S.rowPad)
 local header=CreateFrame("Frame",nil,panel);W.Surface(header,"overlay")
 local measure=W.Label(panel,"","small");measure:Hide()
 local function cells(row,style)
  row.cells={}
  for i=1,#columns do
   local f=W.Label(row,"",style,style=="caps")
   f:SetWordWrap(false);f:SetNonSpaceWrap(false)
   row.cells[i]=f
  end
 end
 local function arrange(row,width,values,names)
  local x=S.rowPad
  local inner=width-S.rowPad*S.officerSecond
  for i,f in ipairs(row.cells)do
   local w=inner*weights[i]
   f:ClearAllPoints();f:SetPoint("LEFT",row,"LEFT",x,S.zero);f:SetWidth(math.max(S.tableMinimum,w-S.grid))
   local value=values[i] or ""
   local size=row==header and T.type.caps or T.type.small
   f:SetFont(T.font.text,size,"")
   f:SetText(value)
   local number=type(value)=="string"and value:match("^[+-]?%d+$")and tonumber(value)
   local natural=f:GetStringWidth()
   if number and natural>f:GetWidth()then
    local fit=math.floor(size*f:GetWidth()/natural)
    if fit>=S.tableFigureMin then f:SetFont(T.font.text,fit,"")
    else
     local digits=value:gsub("^[+-]","")
     local power=#digits-S.indexBase
     f:SetText(string.format("%.1fe%d",number/S.tableNumberBase^power,power))
    end
   end
   f.gameName=names and names[i] or false
   if f.gameName and f:GetStringWidth()>f:GetWidth() then ns.ProfessionView.WordText(f,measure,value,S.profNameLines)end
   x=x+w
  end
 end
 cells(header,"caps")
 local list=W.WholeList(panel,function(owner)
  local row=CreateFrame("Button",nil,owner)
  row:SetHeight(S.buttonH);W.Surface(row,"overlay")
  cells(row,"small")
  return row
 end,function(row,entry,d)
  row.entry=entry
  local values,tip,names,apply=bind(row,entry,d)
  arrange(row,row:GetWidth(),values,names)
  W.Tip(row,tip or table.concat(values," · "))
  if apply then apply(row)end
 end,W.RowIdentity,S.buttonH+S.grid)
 local empty=W.Label(panel,"","small",true);empty:SetPoint("TOPLEFT",S.rowPad*S.officerSecond,-S.tableTop-S.rowPad)
 list.panel,list.heading,list.header,list.empty,list.columns=panel,heading,header,empty,columns
 list.endGap=S.grid
 function list:LayoutTable(w,h)
  local layout=ns.Layout
  local inner=w-S.rowPad*S.officerSecond
  layout.Place(header,panel,S.rowPad,S.tableTop-S.buttonH-S.grid,inner,S.buttonH)
  local viewport=h-S.tableTop-S.rowPad-(self.bottomInset or 0)
  self:Resize(inner,math.max(1,viewport))
  layout.Place(self,panel,S.rowPad,S.tableTop,inner,viewport)
  arrange(header,self.rowWidth or inner,columns)
  empty:SetWidth(inner-S.rowPad*S.officerSecond)
 end
 function list:RefreshTable(rows,d,subject,emptyText)
  self:Refresh(rows,d,subject)
  empty:SetText(emptyText or "")
  empty:SetShown(#rows==0 and emptyText~=nil)
 end
 return list
end

function W.StatusLine(parent,width)
 local f=CreateFrame("Frame",nil,parent);f:SetSize(width,T.RowHeight({T.type.small}))
 f.icon=W.Symbol(f,"bullet");f.icon:SetPoint("LEFT",S.rowPad,S.zero)
 local icon=f.icon;T.OnChange(f,function()icon:SetVertexColor(unpack(T.accent[2]))end)
 f.message=W.Label(f,"","small");f.message:SetWidth(width-S.rowPad-S.rowPad-S.badge);f.message:SetPoint("LEFT",S.rowPad+S.badge,S.zero)
 f.message:SetWordWrap(false)
 local line=W.Texture(f,"BORDER");line:SetVertexColor(unpack(T.color.line));line:SetPoint("BOTTOMLEFT");line:SetPoint("BOTTOMRIGHT");line:SetHeight(T.Pixel(f))
 return f
end

-- A window-relative result slot shared by every points view. Appearance never reflows controls.
function W.FitLines(font,text,height,measured)
 font.fullText=text or "";font:SetText(font.fullText)
 if (measured or font:GetStringHeight())<=height then return end
 local prefix=font.fullText
 repeat
  prefix=prefix:match("^(.-)%s+%S+%s*$")or ""
  font:SetText(prefix.."…")
 until prefix==""or font:GetStringHeight()<=height
end
function W.ResultLine(parent,inline)
 local slot=CreateFrame("Frame",nil,parent);slot:SetClipsChildren(true)
 if not inline then ns.Layout.ResultSlot(slot)end
 local f=W.Label(slot,"","small");f:SetWidth(S.pointsResultW);f:SetWordWrap(true);f:SetNonSpaceWrap(true);f:SetPoint("TOPLEFT")
 f.resultSlot=slot;f.inlineResult=inline;return f
end
function W.SetResult(font,text)W.FitLines(font,text,S.pointsResultH)end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Widgets.lua"]=true end
