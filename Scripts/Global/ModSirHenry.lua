--[[
Description:    The "NPC"
Author:         Henrik Chukhran, 2022 - 2027
]]

local A, B, C, D, E, F = 0, 1, 2, 3, 4, 5

local function SetBranch(t)
	QuestBranch(t.NewBranch)
end

QuestNPC = 449

local greeting = {
    "Greetings and Salutations, adventurer. My name is Henrik Chukhran and i'm creator of this mod.\n\n"..
    "Welcome to the Amber Island! \n\nI hope you enjoy this mod as much as I enjoyed creating it.\n\n"..
    "Good luck!",
}
Greeting(greeting)

-- Features
NPCTopic{
    Slot        =   A,
    Topic       =   "Features...",
    Branch      =   "",
    NewBranch   =   "SirHenryFeatures",
    Ungive      =   SetBranch,
    Text        =   "This mod brings not only brand-new content to explore but also a host of new features and quality-of-life improvements."
}

NPCTopic{
    Slot        =   A,
    Branch      =   "SirHenryFeatures",
    Texts       =
    {
        Topic   = 	"Overview",
        Ungive  =   "This mod introduces several of new features:\n\n"..
                    "- Unique levels that push the limits of the old game engine, offering much higher quality than the original game.\n\n"..
                    "- A mercenary mechanic with special summoned upgradeable monsters that will fight alongside you. \n\n"..
                    "- Warrior mode offers a more challenging gameplay experience with altered mechanics and additional content exclusive to this difficulty.\n\n"..
                    "- Temple resurrection: If you die, you will be respawned near the entrance of the last temple you visited.\n\n"..
                    "- Enhanced AI with upgraded behaviors, better experience with fountains and altars, improved teachers, safe rooms in dungeons, polished bounty hunt and lots of minor stuff that you might notice in time."
    },
}

NPCTopic{
    Slot        =   B,
    Branch      =   "SirHenryFeatures",
    Texts       =
    {
        Topic   = 	"Warrior Mode",
        Ungive  =   "Warrior Mode is designed for Might and Magic veterans " ..
                    "who are capable of completing the vanilla games with " ..
                    "any party composition or even solo, offering a more " ..
                    "challenging gameplay experience tailored to their skill level.\n\n" ..
                    "- More powerful monsters, though fewer in number in certain encounters.\n\n" ..
                    "- A harsher economy that encourages careful money and resource management.\n\n" ..
                    "- Additional events that cause trouble throughout the adventure.\n\n" ..
                    "- Altered and sometimes entirely alternative questlines " ..
                    "designed to make your journey more difficult.\n\n" ..
                    "These hardships come with rewards. Players will " ..
                    "experience additional content exclusive to Warrior Mode, " ..
                    "including altered level layouts, new encounters, and even " ..
                    "extra dungeons here and there to reward their efforts."
    },
}

NPCTopic{
    Slot        =   C,
    Branch      =   "SirHenryFeatures",
    Texts       =
    {
        Topic   = 	"Game Launcher",
        Ungive  =   "The mod comes with the newly designed Amber Launcher, " ..
                    "which helps you keep the mod up to date, conveniently " ..
                    "adjust various game settings, install localisations, " ..
                    "and even manage smaller mods to customise your " ..
                    "gameplay experience."
    },
}

NPCTopic{
    Slot        =   D,
    Branch      =   "SirHenryFeatures",
    NewBranch   =   "",
    Ungive      =   function(t)
                        SetBranch(t)
                        Message(greeting.Texts.Greet)
                    end,
    Texts       =
    {		
        Topic   = 	"Back"
    },
}


-- Socials
NPCTopic{
    Slot        =   B,
    Branch      =   "",
    Topic       =   "Discord",
    Text        =   "I invite you to join the mod's Discord channel, where we can discuss the mod and everything related to Might and Magic. Please report any bugs there as well.\n\nLink:\nhttps://discord.gg/MhmZGrGxV4"
}

-- Support
NPCTopic{
    Slot        =   C,
    Branch      =   "",
    Topic       =   "Future & Support",
    Text        =   "I plan to continue developing the mod with the aim of creating a full-fledged adventure featuring numerous outdoor maps and a plethora of dungeons, all designed to offer a gameplay experience reminiscent of the original games.\n\nYour support is invaluable to the continued development of this mod. The best way to support this project is through Patreon.:\n\nwww.patreon.com/HenrikChukhran\n\nCheck out mod's Website: www.mightandmagicmod.com"
}

-- Special Thanks
NPCTopic{
    Slot        =   D,
    Branch      =   "",
    NewBranch   =   "SirHenryThanks",
    Ungive      =   SetBranch,
    Topic       =   "Special Thanks...",
    Text        =   "Amber Island would not have been possible without the " ..
                    "help, encouragement, and generosity of many wonderful " ..
                    "people. I would like to take a moment to acknowledge " ..
                    "those who helped bring this project to life."
}

NPCTopic{
    Slot        =   A,
    Branch      =   "SirHenryThanks",
    Topic       =   "Hall of Honour",
    Text        =   "First and foremost, I would like to thank my beloved " ..
                    "parents, Natasha and Eduard, and the love of my life, Anastasiia, for always believing " ..
                    "in me and supporting me throughout this journey.\n\n" ..
                    "A big thank you to Sergey Rozhenko, also known as GrayFace, " ..
                    "for creating wonderful tools such as MMEditor and " ..
                    "MMExtension, which made this mod possible.\n\n" ..
                    "My deepest gratitude goes to my first Patreon supporters. " ..
                    "Without you, this project would not have been possible:\n\n" ..
                    "BVB, Alkapivo, Dr. Matt Barton, DakiMana, Rapscallion, " ..
                    "FarOffNebula, Simply Be, Luc Nunya, Simon Poirot, " ..
                    "Elric D, Outbox, Rabid_Wolverine, Mathias.\n\n" ..
                    "Very special thanks to Alkapivo for her long-standing " ..
                    "support, unwavering belief in the project, dedication, " ..
                    "and continuous encouragement.\n\n" ..
                    "Special mention to Irakli Elizbarashvili, Wardens of Chaos developer, for his long-time " ..
                    "support and friendship."
}

NPCTopic{
    Slot        =   B,
    Branch      =   "SirHenryThanks",
    Topic       =   "Contributors & Testers",
    Text        =   "Special thanks to those who contributed their time, " ..
                    "skills, and knowledge to the project:\n\n" ..
                    "eksekk - for technical assistance.\n" ..
                    "DaveHern - for technical support and his wonderful " ..
                    "overhaul mods.\n" ..
                    "Bademus Octavian Juvenal - for concept and fan art.\n" ..
                    "DMStaley - for text reviews, contributions, testing, " ..
                    "and channel moderation.\n" ..
                    "Cayhen_ - for additional assistance, testing, " ..
                    "and channel moderation.\n\n" ..
                    "Many thanks to everyone who participated in beta " ..
                    "testing and helped polish the adventure:\n\n" ..
                    "Alkapivo, Cayhen_, DMStaley, Eevee Chan, Malekith, " ..
                    "Nak, Angstschweiss, Bunny, Loki, Singatias, " ..
                    "Cerebrvm, Van Gogh, Lady Insanse, crpgnut."
}

NPCTopic{
    Slot        =   C,
    Branch      =   "SirHenryThanks",
    Topic       =   "Patreon Supporters",
    Text        =   "I would like to express my gratitude to everyone " ..
                    "who has supported Amber Island on Patreon. Your " ..
                    "generosity and continued support help keep the " ..
                    "project alive and make its further development " ..
                    "possible.\n\n" ..
                    "BVB, Alkapivo, Dr. Matt Barton, DakiMana, Rapscallion, " ..
                    "FarOffNebula, Simply Be, Luc Nunya, Simon Poirot, " ..
                    "Elric D, Outbox, Rabid_Wolverine, Mathias, " ..
                    "Gabe Oland, V Ramnares, Ivan Jovanovic, James Ward, " ..
                    "Tristan Tzara, Laurens, Mate Alac, ClearSky, " ..
                    "Radu Gheorghiu, Nekii Plankter, Tomasz Czaczka, " ..
                    "Mercs, Artem Batogovsky, Stephen Cibulas, " ..
                    "Tom Seeliger, Crappy McCrappen, Itamar Ben Hur.\n\n" ..
                    "Thank you all for being part of this adventure!"
}

NPCTopic{
    Slot        =   D,
    Branch      =   "SirHenryThanks",
    NewBranch   =   "",
    Ungive      =   function(t)
                        SetBranch(t)
                        Message(greeting.Texts.Greet)
                    end,
    Topic       =   "Back"
}
