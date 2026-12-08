-- Realm civil dates are independent of the viewer's timezone and DST.
local _,ns=...
local D={day=86400.0,weekdays=7,months=12,firstYear=2000,lastYear=2099,upcomingDays=90,defaultStart=19*3600}
ns.CalendarTime=D
local monthNames={"January","February","March","April","May","June","July","August","September","October","November","December"}
local weekdays={"Sun","Mon","Tue","Wed","Thu","Fri","Sat"}
local floor=math.floor
local function leap(y)return y%4==0 and (y%100~=0 or y%400==0)end
function D.Days(y,m)
 return m==2 and (leap(y) and 29 or 28) or ((m==4 or m==6 or m==9 or m==11) and 30 or 31)
end
local function years(y)
 local n=y-1
 return 365*n+floor(n/4)-floor(n/100)+floor(n/400)
end
local epoch=years(1970)
function D.Civil(y,m,d,h,min)
 if not y or not m or not d or y<1970 or y>2100 or m<1 or m>12 or d<1 or d>D.Days(y,m) then return nil end
 local day=years(y)-epoch+d-1
 for i=1,m-1 do day=day+D.Days(y,i)end
 return day*86400.0+(h or 0)*3600+(min or 0)*60
end
function D.Parts(stamp)
 local day=floor(stamp/D.day)
 local y=1970+floor(day/365.2425)
 while years(y)-epoch>day do y=y-1 end
 while years(y+1)-epoch<=day do y=y+1 end
 local d,m=day-(years(y)-epoch)+1,1
 while d>D.Days(y,m)do d=d-D.Days(y,m);m=m+1 end
 return y,m,d,floor(stamp%86400/3600),floor(stamp%3600/60),((day+4)%7)+1
end
function D.AddMonth(y,m,n)
 local index=m-1+n
 return y+floor(index/12),index%12+1
end
function D.Offset(now)
 local api=C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime
 if type(api)=="function"then
  local ok,c=pcall(api)
  if ok and type(c)=="table"then
   local h,minute=c.hour,c.minute
   if type(h)~="number"or type(minute)~="number"then
    if type(GetGameTime)=="function"then h,minute=GetGameTime()end
   end
   local stamp=D.Civil(c.year,c.month,c.monthDay,h,minute)
   local offset=stamp and stamp-floor(now/60)*60
   if h and minute and offset and math.abs(offset)<=15*3600 then
    -- Realm zones use quarter-hour increments. Round away a possible minute rollover between API reads.
    return floor((offset+450)/900)*900
   end
  end
 end
 return nil
end
function D.ParseDate(value)
 local y,m,d=tostring(value or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
 if not y or tonumber(y)>D.lastYear then return nil end
 return D.Civil(tonumber(y),tonumber(m),tonumber(d))
end
function D.ParseClock(value)
 local h,m=tostring(value or ""):match("^(%d%d?):(%d%d)$")
 h,m=tonumber(h),tonumber(m)
 if h and m and h<24 and m<60 then return h*3600+m*60 end
end
function D.InputDate(stamp)
 local y,m,d=D.Parts(stamp)
 return string.format("%04d-%02d-%02d",y,m,d)
end
function D.InputClock(stamp)
 local _,_,_,h,m=D.Parts(stamp)
 return string.format("%02d:%02d",h,m)
end
function D.Month(y,m)return monthNames[m].." "..y end
function D.Day(stamp)
 local _,m,d,_,_,w=D.Parts(stamp)
 return weekdays[w]..", "..monthNames[m].." "..d
end
function D.ShortDay(stamp)
 local _,m,d,_,_,w=D.Parts(stamp)
 return weekdays[w]..", "..monthNames[m]:sub(1,3).." "..d
end
local function clock(h,m)
 return string.format("%d:%02d %s",(h+11)%12+1,m,h<12 and "am" or "pm")
end
function D.ServerLabel(at,offset)
 local _,_,_,h,m=D.Parts(at+offset)
 return clock(h,m).." server"
end
function D.LocalLabel(at,serverDay,compact)
 if type(date)~="function"then return "local time unavailable"end
 local ok,t=pcall(date,"*t",at)
 if not ok or type(t)~="table"then return "local time unavailable"end
 local _,m,d=D.Parts(serverDay)
 local otherDay=not compact and (m~=t.month or d~=t.day)and (" "..monthNames[t.month].." "..t.day)or ""
 return clock(t.hour,t.min).." local"..otherDay
end
function D.Label(at,offset)
 return D.ServerLabel(at,offset).." · "..D.LocalLabel(at,at+offset)
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["CalendarTime.lua"]=true end
