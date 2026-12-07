-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- English: the source of every text and the fallback for a missing one. See texts.lua for how to translate.
return {
    -- the settings window (F8)
    ["menu.title"] = "TOWN BUILDER",
    ["menu.on"] = "ON",
    ["menu.off"] = "OFF",
    ["menu.option"] = "{1}: {2}", -- {1} the option's name (upper case), {2} ON or OFF
    ["menu.report"] = "SEND DIAGNOSTIC REPORT",
    ["menu.reportMissing"] = "Town Builder: the report plugin is not running. Please attach TownBuilder_native.log and RE_Kenshi_log.txt from the Kenshi folder.",
    ["option.CLICK_PLACEMENT"] = "Place on click inside towns",
    ["option.FORCE_PLACEMENT"] = "Force compatibility",
    ["option.SHOW_TOWN_NOTICE"] = "Show Messages/ Notices",
    ["option.FIX_OUTPOST"] = "Move building to real town",
    ["option.BAILIFF"] = "Town Tax Visits",
    ["option.DEV_MODE"] = "Developer mode (hot reload + probe file)",

    -- placing a building in a town
    ["notice.clickToPlace"] = "Town Builder: click to place a building inside a town",
    ["notice.inTown"] = "Town Builder: you are in {1} - click to place here",
    ["fix.noTown"] = "Town Builder: no town to join here - kept as a normal outpost",
    ["fix.cantTake"] = "Town Builder: {1} can't take buildings - kept as a normal outpost",
    ["fix.added"] = "Town Builder: {1} added to {2} (no outpost created)",

    -- lengths of time
    ["time.day"] = "{1} day",
    ["time.days"] = "{1} days",
    ["time.hour"] = "{1} hour",
    ["time.hours"] = "{1} hours",

    -- the bailiff: messages (the town comes first: the game's message area may cut a long line short)
    ["bailiff.due"] = "{1}: bailiff due in {2}.",
    ["bailiff.failed"] = "{1}: bailiff visit failed, {2}. He tries again at midday.",
    ["bailiff.return"] = "{1}: bailiff gone, back in {2}.",
    ["bailiff.skipped"] = "{1}: no bailiff coming today.",
    ["bailiff.coming"] = "{1}: a {2} bailiff is on his way.",
    ["bailiff.whyNobodyNear"] = "nobody of yours was near",
    ["bailiff.whyBusy"] = "the {1} were busy with another campaign",
    ["bailiff.whyNobodyThere"] = "there was nobody there to collect from",
    ["bailiff.relations"] = "Relations with {1} decreased by {2}",

    -- the bailiff: what he says and what you answer
    ["bailiff.announce1"] = "Open up! The bailiff has come to collect.",
    ["bailiff.announce2"] = "Send out whoever holds property here.",
    ["bailiff.announce3"] = "Do not keep us waiting.",
    ["bailiff.demand"] = "You hold property in this town. Tribute is due: {1} cats.",
    ["bailiff.pay"] = "Fine. Take it. ({1} cats)",
    ["bailiff.refuse"] = "I will not pay.",
    ["bailiff.warning"] = "Then you have made an enemy today.",
    ["bailiff.thanks"] = "The tribute is received. Until next time.",
    ["bailiff.nothing"] = "You have nothing worth collecting. We will be back.",
}
