-- All house labels and editable text use the same cmap check. Never alter content.
local _,ns=...
local T=ns.Theme
local X={};ns.Text=X
function X.Covered(text,key)
 text=tostring(text or ""):gsub("|T.-|t",""):gsub("|A.-|a",""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
 -- WoW 5.1 has no utf8 library. Decode without splitting a multibyte character.
 local i=1
 while i<=#text do
  local a=text:byte(i);local cp,n=a,1
  if a>=240 and a<=244 then cp=a-240;n=4 elseif a>=224 and a<=239 then cp=a-224;n=3 elseif a>=194 and a<=223 then cp=a-192;n=2 elseif a>=128 then return false end
  for j=1,n-1 do local b=text:byte(i+j);if not b or b<128 or b>191 then return false end;cp=cp*64+b-128 end
  if (n==2 and cp<128)or(n==3 and cp<2048)or(n==4 and cp<65536)or cp>1114111 or(cp>=55296 and cp<=57343)then return false end
  if cp~=9 and cp~=10 and cp~=13 then
   local found=false
   for _,range in ipairs(ns.FontCoverage[key])do if cp>=range[1]and cp<=range[2]then found=true;break end end
   if not found then return false end
  end
  i=i+n
 end
 return true
end
function X.Bind(f)
 if f.placeholderText then return f end
 f.placeholderText=true
 local setText,setFont=f.SetText,f.SetFont
 local path,size,flags=T.font.text,T.type.body,""
 local appliedFont,appliedSize,appliedFlags,appliedObject
 local function choose(self,text)
  local key=path==T.font.display and "display"or "text"
  self.placeholderFallback=not X.Covered(text,key)
  local font=path;local native
  if self.placeholderFallback then
   -- Locale-aware stock FontObject. The client owns its script fallback chain.
   -- Do not hard-code FRIZQT: that bypasses the client's locale choice.
   native=ChatFontNormal or GameFontNormal
   font=select(1,native:GetFont())
  end
  if font==appliedFont and size==appliedSize and flags==appliedFlags and native==appliedObject then return end
  local color={self:GetTextColor()}
  if native then self:SetFontObject(native)end
  setFont(self,font,size,flags);self:SetTextColor(unpack(color))
  appliedFont,appliedSize,appliedFlags,appliedObject=font,size,flags,native
 end
 f.placeholderRefreshFont=function(self)choose(self,self:GetText())end
 f.SetFont=function(self,p,s,fl)path,size,flags=p,s,fl;self.placeholderHouseFont=p;choose(self,self:GetText())end
 f.SetText=function(self,text)choose(self,text);return setText(self,text)end
 return f
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Text.lua"]=true end
