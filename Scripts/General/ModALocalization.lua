--[[
Description:    Global strings datatable for locaization
Author:         Henrik Chukhran, 2022 - 2027

Variable name suffix meanings:
    - C: Common
    - G: Global
    - M: Mercs
]]

ModTxt                  = LocalizeAll{
    CNull                       = " ",

    CDoor                       = "Door",
    CDoubleDoor                 = "Double Door",
    CChest                      = "Chest",
    CLever                      = "Lever",
    CSwitch                     = "Switch",
    CButton                     = "Button",
    CLift                       = "Lift",
    CKeyhole                    = "Keyhole",
    CLockedDoor                 = "The Door Is Locked",
    CLockedChest                = "The Chest Is Locked",

    CFurniture                  = "Furniture",
    CBookcase                   = "Bookcase",
    CCabinet                    = "Cabinet",
    CWineRack                   = "Wine Rack",

    CFountain                   = "Fountain",
    CDrinkFountain              = "Drink from the Fountain",
    CRefreshing                 = "Refreshing",
    CNotRefreshing              = "Not Very Refreshing",

    CTeleport                   = "Teleportation Pedestal",
    CTeleportPlatform           = "Teleportation Platform",
    CPortalActivated            = "Portal Is Activated",

    CSafeRoom                   = "Safe Room",
    CHealParty                  = "Heal party (%d food)",
    CRecommendTeacher           = "Recommend: %s",
    CLeaveDungeon               = "Leave Dungeon",
    CEnter                      = "Enter",
    CExit                       = "Leave",

    CHole                       = "Hole",
    CNothing                    = "Nothing Happens",

    CGoldVein                   = "Gold Vein",

    CResidence                  = "Residence",
    CHouse                      = "House",
    CTent                       = "Tent",

    CStatue                     = "Statue",
    CAltar                      = "Altar",

    CTree                       = "Tree",
    CFlower                     = "Flower",

    CBoat                       = "Boat",

    CWell                       = "Well",
    CDrinkWell                  = "Drink from the Well",

    CTrigger                    = "Trigger",
    CVault                      = "Vault",

    CSuccessDisarm              = "You Successfully disarm the trap",

    CNeedTeleportItem           = "You need teleportation stone.",

    CAlreadyPressed             = "Somebody already pressed the button!",

    GDifficultyChoose           = "Choose Difficulty",
    GDifficultyAdventurer       = "Adventurer",
    GDifficultyWarrior          = "Warrior",
    GDifficultyAdventurerText   = "For casual players who have experienced at least one or two of the original adventures.",
    GDifficultyWarriorText      = "For true veterans of the series who no longer find the original adventures challenging.",

    -- Endgame victory screen and the message box shown after it.
    GEndgameScreen      = "Splendid work! By sword or pact, you have broken Magnus's hold on Amber Island and "..
                          "destroyed his infernal mist machine. The fog has lifted, the sea lanes are open, "..
                          "and ships return to the harbor. At last, the island is free.",
    GEndgamePopupBody   = "Thank you for playing Amber Island! I hope you enjoyed this mod as much as I enjoyed "..
                          "creating it. Your victory screen has been saved as MM7_WIN.PCX. Share it on mod's "..
                          "Discord channel!",
    GEndgamePopupSign   = "- Henrik Chukhran, Creator of Amber Island.",
}

FountainTxt                     = LocalizeAll{

    FtTypeFountain              = "Fountain",
    FtTypeWell                  = "Well",
    FtTypeSpring                = "Spring",
    FtTypePool                  = "Pool",
    FtTypeBasin                 = "Basin",
    FtTypeShrine                = "Shrine",
    FtTypeAltar                 = "Altar",

    FtTypeSphere                = "Sphere",
    FtTypeMagicalSphere         = "Magical Sphere",

    FtVerbDrink                 = "Drink from the %s",
    FtVerbUse                   = "Use the %s",
    FtVerbPray                  = "Pray at the %s",
    FtVerbTouch                 = "Touch the %s",

    FtUsesLeft                  = "%s (%d uses left)",
    FtRefreshing                = "Refreshing!",
    FtTemp                      = "(Temporary)",
    FtPermanent                 = "(Permanent)",

    FtRestoreHPSP               = "+%d HP & SP restored",
    FtRestoreHP                 = "+%d HP restored",
    FtRestoreSP                 = "+%d SP restored",

    FtRestoreShortHPSP          = "+%d HP/SP",
    FtHP                        = "+%d HP",
    FtSP                        = "+%d SP",

    FtNameHP                    = "HP",
    FtNameSP                    = "SP",
    FtNameAC                    = "AC",

    FtNameFireRes               = "Fire Resistance",
    FtNameAirRes                = "Air Resistance",
    FtNameWaterRes              = "Water Resistance",
    FtNameEarthRes              = "Earth Resistance",
    FtNameSpiritRes             = "Spirit Resistance",
    FtNameMindRes               = "Mind Resistance",
    FtNameBodyRes               = "Body Resistance",
    FtNameLightRes              = "Light Resistance",
    FtNameDarkRes               = "Dark Resistance",

    FtElemRes                   = "Elemental Resistance",
    FtElemResBonus              = "Elemental Resistance",
    FtSelfRes                   = "Self Resistance",
    FtSelfResBonus              = "Self Resistance",

    FtNameGold                  = "Gold",
    FtNameExp                   = "Experience",
    FtNameSkillPoints           = "Skill Points",
    FtNameLevel                 = "Level",
}

MercTxt                     = LocalizeAll{
    MMercFight              = "Fight",
    MMercDefaultAbout       = "I'm tough and rough.",
    MMercDefaultHired       = "Hired!",
    MMercDefaultGreeting    = "Greetings!",
    MMercDefaultFightTired  = "Too tired.",
    MMercDefaultFireAttempt = "Are you sure?",
    MMercDefaultFireCancel  = "Phew, that was close!",

    MMercTacticsHoldMsg     = "I will \01265523hold this position\01200000 and wait here until you call me back.",
    MMercTacticsFollowMsg   = "I will \01265523follow your lead\01200000 and stay close to the party.",
    MMercStyleDefensiveMsg  = "I will use a \01265523defensive style\01200000, fighting nearby threats without straying too far.",
    MMercStyleAggressiveMsg = "I will use an \01265523aggressive style\01200000 and press the fight until enemies are dealt with.",

    MMercInfoMelee          = "With my trusty weapons, I deliver a formidable melee assault, capable of inflicting \01265523%s\01200000 damage.\n\n",
    MMercInfoMeleeUpgrade   = "	008* Melee:	160%d/3\n",
    MMercInfoRanged         = "I can perform a ranged attack, dealing \01265523%s\01200000 damage to your target.\n\n",
    MMercInfoRangedUpgrade  = "	008* Ranged:	160%d/3\n",
    MMercInfo               = "Greetings!\n\nI am known as \01265523%s\01200000, a mercenary combatant of Level \01265523%d\01200000.\n\n"..
                              "My have a robust health pool of \01265523%d\01200000 and an armor class of \01265523%d\01200000.\n\n"..
                              "%s"..
                              "%s"..
                              "You have my allegiance for \01265523%s\01200000 summons each day, ready to stand by your side!\n\n"..
                              "Upgrades: \n	008* Hit Points:	160%d/3\n	008* Armor Class:	160%d/3\n	008* Level:	160%d/3\n%s%s	008* Summons:	160%d/3",

    MMercUpgradeHP          = "Hit Points",
    MMercUpgradeLevel       = "Level",
    MMercUpgradeSummons     = "Summons",
    MMercUpgradeDamage      = "Damage",
    MMercUpgradeArmor       = "Armor",
    MMercUpgradeMaxed       = "Maxed",
    MMercUpgradeTopic       = "%s (%d/%d) \01265523(%s)",
    MMercGoldPrice          = "%dg",
    MMercGuildPriceTopic    = "%s: %s (%dg)",

    MMercGuildBack          = "Back",
    MMercGuildNext          = "Next",
    MMercGuildPrevious      = "Previous",
    MMercGuildAbout         = "About",
    MMercGuildEmpty         = "It appears we are currently short on mercenaries. Come back later.",
    MMercGuildHire          = "Hire",
    MMercGuildRehire        = "Rehire",
    MMercGuildResurrect     = "Resurrect",
}
