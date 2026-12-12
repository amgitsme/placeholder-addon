-- The sole source of visual values. Semantic data counters are not design tokens.
local _, ns = ...
local T = { hooks = {}, preset = "violet" }
ns.Theme = T
T.color = { selection={.25,.31,.43,1},
 base = { .04,.05,.08,1 }, raised = { .12,.145,.20,1 }, overlay = { .18,.205,.27,1 }, inset = { .24,.27,.34,1 },
 ink = { 0,0,0,1 }, paper = { 1,1,1,1 },
 text = { .94,.96,1,1 }, dim = { .69,.74,.84,1 }, line = { .38,.43,.54,1 },
 shadow = { 0,0,0,.65 }, online = { .2,.92,.62,1 }, queued = { 1,.68,.24,1 }, locked = { .4,.44,.5,1 },
}
T.presets = { violet = { {.57,.3,1,1},{.12,.84,1,1} }, ember = { {1,.24,.32,1},{1,.63,.22,1} }, emerald = { {.08,.7,.52,1},{.48,1,.66,1} }, gold = { {.95,.58,.13,1},{1,.9,.48,1} } }
T.presetOrder = { "violet", "ember", "emerald", "gold" }
T.popup = {
 fill = {
  violet={73/255,73/255,108/255,1},
  ember={99/255,68/255,71/255,1},
  emerald={51/255,82/255,74/255,1},
  gold={90/255,74/255,44/255,1},
 },
 shadow={0,0,0,.8}, slotContrast=1.43, panelContrast=1.77,
}
T.font = { display = "Interface\\AddOns\\Placeholder\\Media\\Fonts\\Barlow Condensed.ttf", text = "Interface\\AddOns\\Placeholder\\Media\\Fonts\\Exo.otf" }
T.type = { points=32,bankFine=7,title=20,body=14,small=12,caps=11 }
T.s = { zero=0,indexBase=1, pixel=1, half=.5, full=1, faint=.45, hover=.86, press=.62, grid=4, gap=6, pad=16, inset=24,
 windowW=1040,shortPageH=376,heroMax=220,rail=104,railFoot=56,navIcon=24,
 searchW=280,
 columns=4,classColumns=3,icon=40,badge=24,edge=4,dot=8,
 radius=12,circleRadius=20,shadow=16,shadowLayers=4,statCount=3,chipW=112,
 motdSpacing=4,emblem=40,emblemX=24,aboutLogoH=32,
 buttonW=160,toggleW=240,drawerW=320,emptyIcon=64,emptyY=-72,
 aboutLibY=76,aboutSupportY=96,aboutH=112,aboutVersionY=48,
 
 scaleMin=.65,scaleMax=1.35,scaleStep=.05,scaleDefault=1,sliderW=280,sliderH=20,
 toastW=300,toastH=72,toastNoteLines=4,toastX=-24,toastY=24,searchRows=7,
 profLeft=240,profDetail=240,
 profNameLines=1,profMark=4,profMarkInset=8,profItemIcon=28,profItemInset=52,profDetailIcon=40,profDetailInset=64,profTitleLines=2,profMetaLines=2,profNameW=256,profMetaW=304,profCountW=72,profBarH=4,profBarRadius=2,
 profMainX=256,
 profDrawerW=272,
 profSearchCap=7,
 bankToggleX=496,
 pointsStepW=36,pointsActionW=128,pointsBalanceW=256,pointsMetaX=288,pointsMetaW=584,pointsColumns=2,pointsBagMax=5,pointsFramesMax=13,pointsToastMax=64,pointsSeenMax=2048,
 officerActionSlots=3,officerSecond=2,officerThird=3,officerLeft=464,officerRight=408,officerNavW=112,officerAuditNavW=160,officerFieldW=324,officerActionW=124,officerStatusLines=2,officerPreviewLines=5,
 pointsResultBottom=24,pointsResultH=30,pointsResultW=728,pointsPrimaryW=224,guideRewardCost=150,guideSteps=4,guideRailW=144,guideRailY=52,guideListY=96,guideListH=360,guideMessageY=60,guideNumberW=120,guidePrimaryW=200,guideSaveW=208,pointsSetupW=760,pointsSetupH=568,pointsRankW=328,pointsRankColumns=2,pointsWarningY=48,pointsRanksY=104,pointsNamesY=288,pointsStartY=344,pointsPreviewY=388,pointsMessageY=428,
 
 bankLeft=512,bankRight=360,bankRightX=528,
 bankHeaderGoldW=288,bankHeaderStatsX=304,bankHeaderStatsW=264,bankHeaderScanX=584,bankHeaderScanW=288,
 bankActorW=180,
 bankSlotIcon=28,bankGridCols=14,bankGridRows=7,bankGroupSlots=14,bankGroupCols=2,
 bankTabW=104,bankGridX=144,bankGridW=728,
 bankGridNoteW=128,bankSlotCountW=36,
 bankFilterW=240,bankQualityX=248,bankTypeX=376,bankUsableX=504,bankSortX=640,bankControlW=120,
 bankMemberX=264,bankTabX=512,bankHistoryModeX=640,bankSmallControl=80,
 bankDonorBlankH=152,bankPodiumCount=3,bankDonorScoreW=160,bankRankW=36,bankValueW=176,
 bankHomeGoldW=256,bankHomeDonorX=568,bankHomeDonorW=304,
 
 bankMinute=60,bankHour=3600,bankDay=86400,bankWeek=604800,bankMonth=2592000,bankCopper=100,bankGold=10000,
 bankScoreChars=22,bankStackThreshold=100000,bankQualityMax=7,bankRecent=4,bankSearchCap=7,

 compactThreshold=220,segmentGap=4,capsSpacing=1,artCrop=.08,artEnd=.92,navPillW=88,navPillX=8,scrollbar=12,
 }
-- One vertical rhythm. Heights are sums of content, never independent allowances.
local S=T.s
S.calendar = {
 eventRowH=72, chipsPerDay=3, monthWeeks=6, chipTimeSize=11, moreH=18,
 titleW=370, dateW=130, timeW=88, durationLabelW=104, durationColumnW=110, sizeLabelW=85,
 notesH=64, kindW=128, repeatW=144, endLabelW=142, searchW=260, inviteW=340, inviteShare=.37,
 submitW=156, navW=98, previousW=82, dayNavW=70, openW=144, inviteButtonW=138, backToMonthW=136,
 approveW=110, reviseW=145, declineW=86, proposalW=126, skipW=132, cancelW=118, backW=76,
 declineFieldW=460, confirmW=122, scopeW=124, answerW=96,
 rulesSaveW=124, defaultsW=140, rulesBackW=130, rankNameShare=.38, rankSwitchW=64,
 queueShare=.45, queueColumns={.43,.32,.25},
 quickSignW=114, signupChoiceW=128, waitActionW=152, roleChoiceW=88, statusChoiceW=114,
 specW=174, signupNoteW=484, slotColumnW=91, rosterRowH=60, rosterCompactH=46, gearW=112, benchW=78,
 sortW=104, sortLabelW=58, attendW=114, attendChoiceW=82, inviteGroupW=112,
 templateW=134, templateRowH=48, templateSaveW=124,
}
S.diagnosticsCopyH=46;S.guideEditH=22;S.guideCellPad=2;S.guideRowGap=3;S.bodyKnob=12;S.rowPad=8;S.lineGap=6;S.textBarGap=6;S.rowGap=6;S.hitMin=28;S.markPad=6;S.heroInset=8;S.heroRadius=S.markPad
function T.RowHeight(lines,bar,icon)
 local text=S.zero
 for i,h in ipairs(lines) do text=text+h+(i>S.indexBase and S.lineGap or S.zero) end
 local content=math.max(icon or S.zero,math.max(S.zero,((icon or S.zero)-text)*S.half)+text+(bar and S.textBarGap+bar or S.zero))
 return math.max(S.hitMin,S.rowPad+content+S.rowPad)
end
S.contentX=S.rail+S.inset
S.contentW=S.windowW-S.contentX-S.inset
S.profMain=S.contentW-S.profLeft-S.profDetail-S.pad-S.pad
S.profDetailX=S.profMainX+S.profMain+S.pad
S.profHomeW=S.contentW
S.cardW=math.floor((S.contentW-S.pad*S.columns)/S.columns)
S.memberCard=T.RowHeight({T.type.body,T.type.small,T.type.caps},nil,S.icon)
S.memberDense=T.RowHeight({T.type.body},nil,S.badge)
S.memberCardExtent=S.memberCard+S.rowGap;S.memberDenseExtent=S.memberDense+S.rowGap
S.profPageExtent=T.RowHeight({T.type.small,T.type.caps},nil,S.profItemIcon)+S.rowGap
S.profReagentIcon=20;S.profReagentExtent=T.RowHeight({T.type.small},nil,S.profReagentIcon)+S.rowGap
S.profLeftWeight=.8;S.profRightWeight=1.08
S.profPageLeftMin=236;S.profPageMainMin=340;S.profPageRightMin=264
S.profExtent=T.RowHeight({T.type.small,T.type.caps},S.profBarH,S.profItemIcon)+S.rowGap
S.bankExtent=T.RowHeight({T.type.small,T.type.caps,T.type.caps},nil,S.profItemIcon)+S.rowGap
S.bankDonorExtent=T.RowHeight({T.type.small,T.type.caps,T.type.caps},S.profBarH)+S.rowGap
S.bankDrawerExtent=T.RowHeight({T.type.small,T.type.caps},nil,S.profItemIcon)+S.rowGap
S.chipH=T.RowHeight({T.type.title,T.type.caps})
S.buttonH=T.RowHeight({T.type.small});S.searchH=S.buttonH
S.heroChipRight=S.inset+S.buttonH+S.rowGap
S.section=T.type.title+S.rowGap;S.header=S.buttonH+S.rowGap
S.nav=T.RowHeight({S.navIcon,T.type.caps});S.navExtent=S.nav+S.rowGap
S.navIconY=-S.rowPad;S.navLabelY=-S.rowPad-S.navIcon-S.lineGap;S.navPillH=S.nav
S.officerStatusH=T.RowHeight({T.type.small})
S.officerNavY=-(S.officerStatusH+S.rowGap)
S.officerControlsY=S.officerNavY-S.buttonH-S.rowGap
S.officerBodyY=S.officerControlsY-S.buttonH-S.rowGap
S.officerBodyH=S.contentH or S.zero
S.controlsY=-(S.buttonH+S.rowGap);S.listY=S.controlsY-S.buttonH-S.rowGap
S.profTop=S.buttonH+S.rowGap;S.profHead=S.profTop+S.rowGap
-- Preserve the 648-unit outer window; all height recovered from the hero goes to content.
S.windowH=667
S.hero=math.max(S.emblem,S.chipH)+S.rowPad+S.rowPad
S.emblemY=-S.rowPad;S.heroStatsY=-S.rowPad
S.windowBody=S.windowH-S.hero
S.contentTop=S.hero+S.rowGap;S.drawerTop=S.hero
S.contentH=S.windowH-S.contentTop-S.header-S.inset
S.officerBodyH=S.contentH+S.officerBodyY
S.officerPreviewH=T.type.small*S.officerPreviewLines+S.lineGap*(S.officerPreviewLines-S.indexBase)
S.officerFooterH=S.officerPreviewH+S.buttonH+S.rowGap+S.rowPad+S.rowPad
S.officerFormH=S.officerBodyH-S.officerFooterH-S.rowGap
S.officerFieldH=T.RowHeight({T.type.caps,S.buttonH})
S.officerExtent=T.RowHeight({T.type.small,T.type.caps,T.type.caps})+S.rowGap
S.profListH=S.contentH-S.profHead-S.buttonH-S.rowGap-T.type.small-S.rowGap-T.type.small-S.rowGap
S.profPromptY=-(S.contentH-T.type.small-S.rowGap-T.type.small)
S.profScanY=-(S.contentH-T.type.small)
S.bankHeaderH=T.RowHeight({T.type.caps+S.lineGap+T.type.caps,T.type.small})
S.bankHeadH=S.bankHeaderH
S.bankModeY=-(S.bankHeadH+S.rowGap)
S.bankControlsY=S.bankModeY-S.buttonH-S.rowGap
S.bankExtraY=S.bankControlsY-S.buttonH-S.rowGap
S.bankBodyY=S.bankExtraY-S.buttonH-S.rowGap
S.bankBodyH=S.contentH+S.bankBodyY
S.bankTabH=T.RowHeight({math.max(T.type.small,S.badge),T.type.caps})
S.bankTabsY=S.bankControlsY;S.bankGridY=S.bankTabsY-S.bankTabH-S.rowGap
S.bankSlot=T.RowHeight({},nil,S.bankSlotIcon);S.bankSlotPitch=S.bankSlot+S.rowGap
S.bankGridH=S.contentH+S.bankGridY
S.bankSlotCountY=-(S.bankSlot-S.rowPad-T.type.caps)
S.bankGridNoteY=S.bankGridY
S.bankPodiumH=T.RowHeight({T.type.small,T.type.caps,T.type.caps},S.profBarH)
S.bankPodiumLowH=S.bankPodiumH;S.bankPodiumLift=S.zero
S.bankPodiumY=S.bankExtraY
S.bankDonorListY=S.bankPodiumY-S.bankPodiumH-S.rowGap
S.bankPinnedH=S.bankPodiumH
S.bankPinnedY=-(S.contentH-S.bankPinnedH)
S.bankDonorH=S.bankDonorListY-S.bankPinnedY-S.rowGap
S.bankDonorDetailH=S.contentH+S.bankDonorListY
S.feedRowH=T.RowHeight({T.type.small},nil,S.badge)
S.homeOnlineH=S.memberCardExtent+S.memberCardExtent
S.feedY=-(S.section+S.homeOnlineH+S.section)
S.profHomeH=S.chipH;S.bankHomeH=T.RowHeight({T.type.small,T.type.small})
S.bankHomeY=-(S.contentH-S.bankHomeH)
S.profHomeY=S.bankHomeY+S.rowGap+S.profHomeH
S.homeProfessionFeedH=S.feedY-S.profHomeY-S.rowGap
S.bankHomeReserve=S.bankHomeH+S.profHomeH+S.rowGap+S.rowGap
S.searchRowH=T.RowHeight({T.type.caps,T.type.small})
S.searchOverlayH=(S.searchRowH+S.rowGap)*S.searchRows+S.rowGap
S.settingsScaleY=-(S.section+S.buttonH+S.rowGap)
S.settingsToggleY=S.settingsScaleY-T.type.body-S.lineGap-S.sliderH-S.rowGap
S.settingsAboutY=S.settingsToggleY-S.buttonH-S.rowGap-S.buttonH-S.rowGap
S.bankNoticeX=S.chipW*5+S.segmentGap*4+S.gap;S.bankNoticeW=S.contentW-S.bankNoticeX
function T.NumberFont(value,width,preferred)
 return math.min(preferred,math.floor(width/(#string.format("%.0f",value)*.65)))
end
S.pointsColumnW=(S.contentW-S.pad)*S.half
S.pointsRightX=S.pointsColumnW+S.pad
S.pointsBodyY=S.bankControlsY
S.pointsBodyH=S.contentH+S.pointsBodyY
S.pointsBannerH=T.RowHeight({T.type.small,T.type.small})
S.pointsListY=-(S.pointsBannerH+S.rowGap+T.type.title+S.rowGap)
S.pointsTopH=math.floor((S.pointsBodyH+S.pointsListY-T.type.title-S.rowGap-S.rowGap)*S.half)
S.pointsLowerTitleY=S.pointsListY-S.pointsTopH-S.rowGap
S.pointsLowerY=S.pointsLowerTitleY-T.type.title-S.rowGap
S.pointsLowerH=S.pointsBodyH+S.pointsLowerY
S.pointsConfirmW=S.pointsColumnW-S.pad-S.pad
S.pointsStepperX=S.pad+S.pointsStepW+S.rowGap
S.pointsQuantityX=S.pointsStepperX+S.pointsStepW+S.rowGap
S.pointsActionX=S.pointsColumnW-S.pad-S.pad-S.pointsActionW
S.pointsHomeLinkW=160
S.homeAffordableNames=2;S.homeOnlineNames=6;S.homeClassLegend=5;S.homeProfessionRows=5;S.homeActivityMin=S.hitMin+S.hitMin+S.inset;S.homeColumns=2;S.homeTileW=(S.contentW-S.rowGap)*S.half
S.homePeopleW=S.homeTileW;S.homeStepW=(S.contentW-S.inset-S.inset)/3
S.homeInvitationH=T.RowHeight({T.type.small})
S.introTop=S.section+S.rowGap;S.introStepIcon=S.badge;S.introButtonW=S.buttonW
S.homeRowMin=100;S.homePeopleMin=148;S.homePeopleWeight=1.4
S.rewardsUpperWeight=1.2;S.rewardsRowMin=100
S.officerFourth=4;S.introPanelH=300;S.officerListWeight=2.4;S.officerListMin=400;S.officerDetailMin=256;S.officerPanelMin=120;S.officerEmptyH=170;S.panelSparseMax=.20
S.emptyPanelWidth=.7;S.emptyPanelHeight=.22
S.vaultSlotMin=24;S.vaultItemIcon=28;S.vaultCheckoutMin=292;S.vaultCheckoutRow=90
S.vaultStepperW=116;S.vaultPopoverW=340;S.vaultFieldRow=54
S.bankSummaryH=36;S.tableMinimum=1;S.bankStatCount=4;S.bankPointsTile=5
S.bankTableWeights={Stock={.60,.19,.21},History={.24,.18,.37,.21},Detail={.38,.25,.37},Donors={.12,.35,.31,.22}}
S.bankStockFilterWeights={1.6,1,1,1,1,1.75};S.bankHistoryFilterWeights={1.7,1.55,.85,1.65}
S.bankDonorFilterWeights={2.5,1,2};S.bankDonorSimpleWeights={2.5,3}
S.bankTableWeight=1.2;S.bankTableMin=320;S.bankDetailMin=270
S.officersTableWeights={.31,.32,.15,.22};S.officersRecordsMin=300;S.officersDetailsMin=340;S.officersDetailsWeight=1.16
S.officerActionShare=.25;S.officerTopBalances=3;S.officerRecentChanges=4;S.officerRecentAwards=5;S.officerAuditActions=10
S.pointsRequestWidths={.38,.07,.10,.23,.22};S.pointsEarnWidths={.40,.25,.35};S.pointsEarnWeight=.50;S.statementIcon=16;S.tableFigureMin=8;S.tableNumberBase=10
S.tableTop=S.section+S.buttonH+S.rowPad+S.grid
S.vaultAckTick=.25;S.vaultAckTimeout=15
S.bankEmptyPanelH=100;S.bankGridWeight=5.7;S.bankListWeight=1.4;S.bankFilterPanelH=62;S.guideHeadH=40;S.guideFooterH=60
S.memberModeW=68;S.memberChoiceW=120;S.memberClassW=140;S.memberNameInset=38
S.memberColumnWeights={27,6,10,19,19,12,7}
S.memberEmptyH=120;S.settingsAppearanceH=148;S.settingsPreferencesH=96;S.settingsDetailsH=180;S.settingsScaleOffset=72;S.profMainWeight=1.6;S.profEmptyWeight=2.7;S.profEmptyH=200;S.profScanPanelH=46
S.profCatalogueWeight=.5;S.officerSparseWeight=.4;S.rewardsMinColumn=360;S.panelWeightCap=3
S.profCatalogueMin=240
T.crafting = {
 formSplit=.45, orderListSplit=.36, tipOffset=120, dateChoice=75, tabWidth=85,
 noteWidth=300, crafterSearchWidth=250, orderSearchWidth=190, itemSearchWidth=290, reasonWidth=220,
 chooserLevel=5, trackerWidth=300, trackerOffsetX=-28, trackerOffsetY=-210,
 trackerHeaderReserve=95, trackerMaxHeight=260, trackerInlineReagents=5,
}

T.contrast = { minimum=4.5,channelMax=255,inkStep=.05, markLayer=2 }
T.motion = { guidePoll=.1,guideConfirm=5, pointsCount=.3,pointsTick=.03,pointsNotice=30,hover=.12,page=.18,drawer=.25,pulse=1.6,toast=4,toastGap=20,toastQueue=3,rise=8,pageSlide=12,
 profRefresh=.05,noticeRefresh=2,
 cursorOn=1,cursorOff=.5,
 hoverEase="OUT",pageEase="OUT",drawerEase="OUT",pulseEase="IN_OUT" }
T.media = { white="Interface\\Buttons\\WHITE8X8", rounded="Interface\\AddOns\\Placeholder\\Media\\Rounded-%d.tga",body="Interface\\AddOns\\Placeholder\\Media\\Body-%d.tga",ring="Interface\\AddOns\\Placeholder\\Media\\Ring-%d.tga",shadow="Interface\\AddOns\\Placeholder\\Media\\Shadow.tga",circle="Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",classes="Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES" }
-- One swappable asset set. generate-logo.mjs also derives the static TOC icon.
T.media.logo = {
 aspect=4,
 glyph64="Interface\\AddOns\\Placeholder\\Media\\Logo\\Unfilled-Glyph-64.tga",
 glyph128="Interface\\AddOns\\Placeholder\\Media\\Logo\\Unfilled-Glyph-128.tga",
 glyph256="Interface\\AddOns\\Placeholder\\Media\\Logo\\Unfilled-Glyph-256.tga",
 framed="Interface\\AddOns\\Placeholder\\Media\\Logo\\Unfilled-Framed-64.tga",
 wordmark="Interface\\AddOns\\Placeholder\\Media\\Logo\\Unfilled-Wordmark-512.tga",
 hero="Interface\\AddOns\\Placeholder\\Media\\Logo\\Unfilled-Body-1024.tga",
 cursor="Interface\\AddOns\\Placeholder\\Media\\Logo\\Unfilled-Cursor-1024.tga",
 wordmarkLarge="Interface\\AddOns\\Placeholder\\Media\\Logo\\Unfilled-Wordmark-1024.tga",
}
T.icon = { calendar="ui-hud-calendar-1-up",officers="QuestLog-icon-setting",bank="bags-junkcoin",home="UI-HUD-MicroMenu-GuildCommunities-Up",members="socialqueuing-icon-group",professions="UI-HUD-MicroMenu-Professions-Up",settings="QuestLog-icon-setting",empty="socialqueuing-icon-group",search="common-icon-search",close="common-icon-redx" }
T.order = { home=10,members=20,professions=25,bank=27,calendar=27.5,officers=28,settings=30 }
function T.OnChange(owner, fn) fn=ns.Errors.Wrap("theme:change",fn);T.hooks[owner]=fn;fn(T) end
function T.Forget(owner) T.hooks[owner]=nil end
function T.SetAccent(name)
 if not T.presets[name] then return false end
 T.preset=name;T.accent=T.presets[name]
 for _,fn in pairs(T.hooks) do fn(T) end
 return true
end
T.accent=T.presets.violet
function T.InkText(text,color)
 return string.format("|cff%02x%02x%02x%s|r",math.floor(color[1]*255),math.floor(color[2]*255),math.floor(color[3]*255),text)
end
function T.Class(class)
 local c=RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
 return c and {c.r,c.g,c.b,T.s.full} or T.color.dim
end
function T.Pixel(frame) return T.s.pixel / frame:GetEffectiveScale() end

-- WCAG relative luminance. Select the stronger worst-stop contrast, never a
-- preset-specific foreground. Opaque ink/paper remain stable on hover.
function T.Luminance(c)
 local function linear(v) return v<=.04045 and v/12.92 or ((v+.055)/1.055)^2.4 end
 return .2126*linear(c[1])+.7152*linear(c[2])+.0722*linear(c[3])
end
function T.Contrast(a,b)
 local x,y=T.Luminance(a),T.Luminance(b)
 return (math.max(x,y)+.05)/(math.min(x,y)+.05)
end
function T.OnAccent(accent)
 local a=accent or T.accent
 local dark=math.min(T.Contrast(T.color.ink,a[1]),T.Contrast(T.color.ink,a[2]))
 local light=math.min(T.Contrast(T.color.paper,a[1]),T.Contrast(T.color.paper,a[2]))
 return dark>=light and T.color.ink or T.color.paper
end

-- Hero gradients interpolate in sRGB. The vertical base overlay has zero alpha
-- at the top and base alpha at the bottom (SetGradient VERTICAL bottom, top).
T.heroBand = { strength={violet=.58,ember=.59,emerald=.53,gold=.50}, maxChannelDistance=.50 }
function T.HeroStrength()return T.heroBand.strength[T.preset]end
function T.HeroStops()
 local stops={}
 for j=1,2 do stops[j]={};for i=1,3 do stops[j][i]=T.accent[j][i]*T.HeroStrength() end;stops[j][4]=1 end
 return stops
end
function T.HeroBackground(x,y,width,height)
 local u=math.max(0,math.min(1,x/width))
 local alpha=T.color.base[4]*math.max(0,math.min(1,y/height))
 local c={0,0,0,1}
 for i=1,3 do
  local gradient=(T.accent[1][i]*(1-u)+T.accent[2][i]*u)*T.HeroStrength()
  c[i]=gradient*(1-alpha)+T.color.base[i]*alpha
 end
 return c
end
function T.HeroCorners(rect,width,height)
 local colors={}
 for _,x in ipairs({rect[1],rect[3]}) do
  for _,y in ipairs({rect[2],rect[4]}) do colors[#colors+1]=T.HeroBackground(x,y,width,height) end
 end
 return colors
end
-- Every bilinear colour is a convex combination of the corners: convex WCAG
-- luminance reaches its maximum at a corner. Component minima bound interior
-- minima conservatively for dark ink; light ink gets the exact worst corner.
function T.SurfaceContrast(foreground,colors)
 local low,high={1,1,1,1},0
 for _,c in ipairs(colors) do
  for i=1,3 do low[i]=math.min(low[i],c[i]) end
  high=math.max(high,T.Luminance(c))
 end
 local f,l,h=T.Luminance(foreground),T.Luminance(low),high
 if f>=h then return (f+.05)/(h+.05) end
 if f<=l then return (l+.05)/(f+.05) end
 return 1
end
function T.Readable(colors,preferred)
 for _,c in ipairs({preferred or T.color.text,T.color.text,T.color.paper,T.color.ink}) do
  if T.SurfaceContrast(c,colors)>=T.contrast.minimum then return c end
 end
end
function T.HeroInk(rect,width,height,preferred)
 local c=T.Readable(T.HeroCorners(rect,width,height),preferred)
 assert(c,"Hero band cannot meet contrast floor")
 return c
end

function T.AboutInk()
 local low,high={0,0,0,1},{0,0,0,1}
 for i=1,3 do low[i]=T.color.raised[i]*T.color.raised[4];high[i]=low[i]+1-T.color.raised[4] end
 return T.Readable({low,high},T.accent[1])
end

-- Quality is owned by the viewer's client; neutral text when unavailable.
function T.Quality(quality)
 local c=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
 return c and {c.r,c.g,c.b,T.s.full} or T.color.text
end

-- Guild bank money and feed semantics are presentation tokens, never client mutations.
T.surface = { highlight={1,1,1,.08}, fillRatio=1.12, edgeRatio=1.35 }
T.s.lineSpacing=.25
T.s.symbolTexture=32;T.s.iconSmall=12
T.media.symbol="Interface\\AddOns\\Placeholder\\Media\\Icons\\%s.tga"
T.navTexture={}
for _,key in ipairs({"home","members","professions","bank","calendar","officers","settings"})do T.navTexture[T.icon[key]]=string.format(T.media.symbol,key)end
function T.SymbolText(key,size,color)
 local c=color or T.color.dim;local edge=T.s.symbolTexture
 return string.format("|T%s:%d:%d:0:0:%d:%d:0:%d:0:%d:%d:%d:%d|t",string.format(T.media.symbol,key),size or T.s.iconSmall,size or T.s.iconSmall,edge,edge,edge,edge,math.floor(c[1]*T.contrast.channelMax),math.floor(c[2]*T.contrast.channelMax),math.floor(c[3]*T.contrast.channelMax))
end
T.media.bankUnknown="Interface\\Icons\\INV_Misc_QuestionMark"
T.coin={gold="|cffffd35a",silver="|cffc7d3df",copper="|cffd79a72"}
T.bankKind={deposit={verb="deposited",icon="Interface\\Icons\\INV_Misc_Coin_01",mark="+",color="online"},withdraw={verb="withdrew",icon="Interface\\Icons\\INV_Misc_Coin_02",mark=T.SymbolText("minus",nil,T.color.queued),color="queued"},move={verb="moved",icon="Interface\\Icons\\INV_Misc_Bag_10",mark=T.SymbolText("swap"),color="dim"},repair={verb="paid for repairs",icon="Interface\\Icons\\INV_Misc_Wrench_01",mark="R",color="queued"},withdrawForTab={verb="funded a tab",icon="Interface\\Icons\\INV_Misc_Coin_17",mark="T",color="queued"},buyTab={verb="purchased a tab",icon="Interface\\Icons\\INV_Misc_Coin_17",mark="T",color="queued"},unlockTab={verb="unlocked a tab",icon="Interface\\Icons\\INV_Misc_Coin_17",mark="T",color="dim"},depositSummary={verb="added guild funds",icon="Interface\\Icons\\INV_Misc_Coin_17",mark="+",color="online"}}

T.bankPodiumOrder={1,0,2}
T.s.bankPodiumW=(T.s.contentW-T.s.gap*(T.s.bankPodiumCount-T.s.indexBase))/T.s.bankPodiumCount

function T.LinkInk(rect,width,height)
 local source=T.accent[2];local colors=T.HeroCorners(rect,width,height)
 for amount=S.zero,S.full,T.contrast.inkStep do
  local c={};for i=1,3 do c[i]=math.floor((source[i]*(S.full-amount)+T.color.paper[i]*amount)*T.contrast.channelMax)/T.contrast.channelMax end;c[4]=S.full
  if T.SurfaceContrast(c,colors)>=T.contrast.minimum then return c end
 end
 return T.Readable(colors,T.color.text)
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Theme.lua"]=true end
