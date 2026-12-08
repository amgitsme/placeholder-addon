-- Display-only, session-local client lookup. No frames, saved data or transport.
local _,ns=...
local R={};ns.RecipeItems=R
local function pack(...) return {n=select("#",...),...} end
function R.Call(fn,...)
 if type(fn)~="function" then return nil end
 local values=pack(pcall(fn,...))
 if not values[1] then return nil end
 return unpack(values,2,values.n)
end
local function text(v) if type(v)=="string" and v~="" then return v end end
local function number(v) if type(v)=="number" and v>0 then return v end end
local function icon(v) return number(v) or text(v) end
function R.New(refresh)
 local recipes,items={},{}
 local function item(id,link)
  id=number(id) or (text(link) and tonumber(link:match("item:(%d+)")))
  if not id then return nil end
  local v=items[id]
  if not v then v={id=id,dirty=true};items[id]=v end
  if text(link) then v.link=link end
  if v.dirty then
   v.dirty=false
   local info=C_Item and C_Item.GetItemInfo or GetItemInfo
   local name,hyperlink,quality,_,_,kind,subtype,_,slot,texture=R.Call(info,v.link or id)
   v.name=text(name) or v.name;v.link=text(hyperlink) or v.link
   v.quality=type(quality)=="number" and quality or v.quality
   v.icon=icon(texture) or v.icon;v.kind=text(subtype) or text(kind) or v.kind
   v.slot=text(slot) and text(_G[slot]) or v.slot
   -- A missing icon can still be read without waiting for the full item record.
   if not v.icon then
    local _,_,_,_,texture2=R.Call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant,id)
    v.icon=icon(texture2)
   end
   if (not v.name or not v.icon or not v.link or v.quality==nil) and not v.requested then
    v.requested=true
    local handle=R.Call(Item and Item.CreateFromItemID,id)
    if type(handle)=="table" then
     local done=false
     R.Call(handle.ContinueOnItemLoad,handle,ns.Errors.Wrap("recipe:item-loaded",function()
      if done then return end;done=true;v.dirty=true
      if refresh then refresh() end
     end))
    end
   end
  end
  return v
 end
 local client={}
 function client.Get(id)
  local r=recipes[id]
  if not r or (not r.schematic and (r.checked or 0)<GetTime()) then
   r={recipeId=id,reagents={},checked=GetTime()+1};recipes[id]=r
   local output=R.Call(C_TradeSkillUI and C_TradeSkillUI.GetRecipeOutputItemData,id,{})
   local schematic=R.Call(C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic,id,false)
   if type(output)=="table" then r.link=text(output.hyperlink);r.itemId=r.link and tonumber(r.link:match("item:(%d+)")) end
   if type(schematic)=="table" then
    r.schematic=true
    r.itemId=r.itemId or number(schematic.outputItemID)
    r.quantity=number(schematic.quantityMin);r.quantityMax=number(schematic.quantityMax)
    for _,slot in ipairs(type(schematic.reagentSlotSchematics)=="table" and schematic.reagentSlotSchematics or {}) do
     if type(slot)=="table" and slot.required~=false and type(slot.reagents)=="table" then
      local reagent=slot.reagents[1]
      if type(reagent)=="table" and number(reagent.itemID) then
       r.reagents[#r.reagents+1]={id=reagent.itemID,quantity=number(slot.quantityRequired)}
      end
     end
    end
   end
   r.spellIcon=icon(R.Call(C_Spell and C_Spell.GetSpellTexture,id))
  end
  r.item=item(r.itemId,r.link)
  for _,reagent in ipairs(r.reagents) do reagent.item=item(reagent.id) end
  return r
 end
 return client
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["RecipeItems.lua"]=true end
