-- TabBar default bars. Used when no job file matches.
-- Job files go in data/jobs/ named like RDM_WHM.lua or RDM.lua.
-- Type //tb new in game to make one for your current job.
-- label = text on the button (8 chars max shown)
-- cmd   = game command, or start with // for a Windower/addon command
return {
    -- Bar 1: keys 1-0
    {
        {label = 'Attack',  cmd = '/attack <t>'},
        {}, {}, {}, {}, {}, {}, {},
        {label = 'Check',   cmd = '/check <t>'},
        {label = 'Disengg', cmd = '/attack off'},
    },
    -- Bar 2: Shift + 1-0
    {
        {}, {}, {}, {}, {}, {}, {}, {}, {},
        {label = 'Heal',    cmd = '/heal'},
    },
    -- Bar 3: Ctrl + 1-0
    {
        {label = 'Assist',  cmd = '/assist <p1>'},
        {label = 'Follow',  cmd = '/follow <p1>'},
        {}, {}, {}, {}, {}, {}, {},
        {label = 'Reload',  cmd = '//tb reload'},
    },
}
