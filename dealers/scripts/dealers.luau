--!strict
-- Dealers : acheter de la drogue et des produits aux membres des gangs, selon leur trafic dans le jeu.
--
-- * Près d'un membre d'un gang qui vend, la ligne « BUY <DROGUE> ($prix) » s'ajoute aux actions du jeu (Rond) quand vous le visez (L2),
--   à côté des actions habituelles (Talk, Antagonize… restent celles du jeu). L'appuyer achète une unité
--   (une notification prévient si le liquide manque). Un seul produit par gang.
-- * Paiement en liquide uniquement. Pas de vente avec une étoile ou plus, ni si le gang
--   vous est hostile (22/12 : voir « Hostilité »).
-- * L'objet est remis par la transaction du jeu : ce script dépose une demande dans .data/dealers.json, le
--   module natif du mod (src/dealers.c) la lit. Le prix n'est débité qu'une fois l'objet arrivé dans
--   l'inventaire ; s'il n'arrive pas en 3 s (plus de place…), la demande est annulée et rien n'est débité.
--
-- Un produit par gang, selon le lore (descriptions des gangs du jeu) — 21/12 :
--   Kolt & Associates : Zombix (trafic d'antidouleurs). M7 : weed (leur plantation).
--   San4San : cocaïne. La Polilla Negra : cocaïne (cartel). Guardia Brothers : adrénaline.
--   PTT Youngin$ : à ajouter quand leur modèle sera relevé (le journal note le modèle de tout
--   personnage ciblé qui n'est pas un vendeur connu).
--
-- Script VISE (Luau). GPL-3.0-or-later.

local Liste = require("invite_liste")

local function log(m: string)
    vise.log("dealers: " .. m)
end

if not vise.native.available() then
    log("pas de jeu ici (hôte hors ligne) : rien à faire")
    return
end

local function appel(nom: string, sig: string, ...: any): (boolean, ...any)
    return pcall(vise.native.call, nom, sig, ...)
end

-- ---------------------------------------------------------------------------------------------
-- Produits et gangs
-- ---------------------------------------------------------------------------------------------
type Produit = { nom: string, objet: number, prix: number }
local PRODUITS: { [string]: Produit } = {
    joint = { nom = "Joint", objet = 0xA1DE5A95, prix = 20 },
    coke = { nom = "Coke Baggie", objet = 0x86C4F67D, prix = 120 },
    zombix = { nom = "Zombix", objet = 0x2D06662E, prix = 10 }, -- 15 $ en supérette
    adrenaline = { nom = "Adrenaline", objet = 0x11B52F05, prix = 200 }, -- introuvable en magasin
}

type Gang = { nom: string, modeles: { string }, vend: string }
local GANGS: { Gang } = {
    { nom = "Kolt & Associates", vend = "zombix", modeles = {
        "g_f_m_koltandassoc_00", "g_m_m_koltandassoc_00", "g_m_m_koltandassoc_grd_00", "g_m_m_koltandassoc_ldr_00" } },
    { nom = "San4San", vend = "coke", modeles = {
        "g_f_m_san4san_00", "g_m_m_san4san_00", "g_m_m_san4san_cooks_00", "g_m_m_san4san_grd_00", "g_m_m_san4san_ldr_00" } },
    { nom = "M7", vend = "joint", modeles = {
        "g_f_m_m7mara_00", "g_m_m_m7mara_00", "g_m_m_m7mara_01", "g_m_m_m7mara_grd_00", "g_m_m_m7mara_ldr_00" } },
    { nom = "La Polilla Negra", vend = "coke", modeles = {
        "g_f_m_polillanegra_00", "g_m_m_polillanegra_00", "g_m_m_polillanegra_01", "g_m_m_polillanegra_02",
        "g_m_m_polillanegra_grd_00", "g_m_m_polillanegra_ldr_00" } },
    { nom = "Guardia Brothers", vend = "adrenaline", modeles = {
        "g_f_m_guardia_00", "g_m_m_guardia_00", "g_m_m_guardia_grd_00", "g_m_m_guardia_ldr_00" } },
}

-- Modèle du jeu (clé 64 bits, MurmurHash3 du nom) -> gang.
local PAR_MODELE: { [string]: Gang } = {}
for _, g in GANGS do
    for _, m in g.modeles do
        PAR_MODELE[string.upper(vise.mm3_64(m))] = g
    end
end

-- ---------------------------------------------------------------------------------------------
-- Outils
-- ---------------------------------------------------------------------------------------------
local AUCUN = string.rep("\0", 16)
local PORTEFEUILLE = 0x96F2DE61 -- PATHSET_PLAYER_CURRENCY

local function joueur(): string?
    local ok, ped = appel("PLAYER::PLAYER_PED_ID", "->h")
    if ok and type(ped) == "string" and ped ~= AUCUN then
        return ped
    end
    return nil
end

-- Liquide du joueur ; nil si le jeu ne répond pas (inventaire indisponible).
local function liquide(): number?
    local ok, n = appel("VISE::_ADD_CASH", "u32,i64->i64", PORTEFEUILLE, 0)
    return if ok and type(n) == "number" and n >= 0 then n else nil
end

-- Encadré d'aide du jeu, sur le côté gauche.
local function notifier(texte: string)
    local ok, id, raison = pcall((vise :: any).gameui.notice, "tip", texte, "", nil, 5)
    if not ok or not id then
        log("notification refusée : " .. tostring(if ok then raison else id))
    end
end

local function position(ent: string): (number?, number?, number?)
    local ok, x, y, z = appel("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ent, true)
    if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then
        return x, y, z
    end
    return nil, nil, nil
end

local function distance(a: string, b: string): number
    local ax, ay, az = position(a)
    local bx, by, bz = position(b)
    if ax == nil or bx == nil then
        return math.huge
    end
    local dx, dy, dz = ax - (bx :: number), (ay :: number) - (by :: number), (az :: number) - (bz :: number)
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Debout et conscient (22/12). Le jeu laisse souvent un personnage tué à 6-10 points de vie sans le dire
-- mort : la santé, le corps au sol et l'assommé comptent donc aussi. Ne pas utiliser ici IS_PED_IN_WRITHE,
-- IS_PED_DEAD_OR_DYING ni IS_PED_FATALLY_INJURED : appelées sur chaque voisin, elles figent le jeu
-- (relevé par les auteurs de Kerosene et d'Overkill VI).
local SANTE_A_TERRE = 20
local function vivant(ped: string): boolean
    local ok, existe = appel("ENTITY::DOES_ENTITY_EXIST", "h->b", ped)
    if not ok or existe ~= true then
        return false
    end
    for _, nom in { "ENTITY::IS_ENTITY_DEAD", "PED::IS_PED_RAGDOLL", "PED::WAS_PED_KNOCKED_OUT" } do
        local okm, oui = appel(nom, "h->b", ped)
        if okm and oui == true then
            return false
        end
    end
    local oks, sante = appel("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    return not (oks and type(sante) == "number" and sante <= SANTE_A_TERRE)
end

local function recherche(ped: string): boolean
    local ok, n = appel("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)
    return ok and type(n) == "number" and n > 0
end

local function en_combat(ped: string, joueur_ped: string): boolean
    local ok, c = appel("PED::IS_PED_IN_COMBAT", "h,h->b", ped, joueur_ped)
    return ok and c == true
end

local function modele(ped: string): string?
    local ok, m = appel("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    return if ok and type(m) == "string" then string.upper(m) else nil
end

local function cible_du_joueur(): string?
    local sortie = buffer.create(16)
    local ok, trouve = appel("PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY", "i32,buf,b,b->b", 0, sortie, false, false)
    if ok and trouve == true then
        local e = buffer.readstring(sortie, 0, 16)
        if e ~= AUCUN then
            return e
        end
    end
    return nil
end

local function tampon(s: string): buffer
    local b = buffer.create(#s + 1)
    buffer.writestring(b, 0, s)
    return b
end

-- Personnages autour (tableau du jeu, lu sans risque, comme dans police.luau).
local function autour(ped: string): { string }
    local res: { string } = {}
    local sortie = buffer.create(16)
    local ok = appel("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", ped, sortie, -1)
    if not ok then
        return res
    end
    local adresse = buffer.readu32(sortie, 0) + buffer.readu32(sortie, 4) * 0x100000000
    if adresse == 0 then
        return res
    end
    local tete = vise.memory.read(adresse, 16)
    if tete == nil then
        return res
    end
    local capacite = math.clamp(buffer.readu32(tete, 12), 0, 128)
    local contenu = vise.memory.read(adresse, 8 + 16 * (capacite + 1))
    if contenu == nil then
        return res
    end
    local i = 8
    while i + 16 <= buffer.len(contenu) do
        local h = buffer.readstring(contenu, i, 16)
        if h ~= AUCUN and h ~= ped then
            table.insert(res, h)
        end
        i += 16
    end
    return res
end

-- ---------------------------------------------------------------------------------------------
-- Hostilité (22/12) : ce que le jeu dit du personnage envers vous
-- ---------------------------------------------------------------------------------------------
local RANCUNE = 60.0 -- s : après une bagarre, tout le gang refuse de vendre pendant ce temps
local RELATION_HOSTILE = 5 -- relation du jeu : 5 et plus = ennemi (255 = aucune)
local horloge = 0.0
local rancunes: { [string]: number } = {} -- gang -> heure jusqu'à laquelle il refuse
local raisons_notees: { [string]: string } = {}

local function relation(ped: string, joueur_ped: string): number?
    local ok, n = appel("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", ped, joueur_ped)
    return if ok and type(n) == "number" then n else nil
end

local function vrai(nom: string, sig: string, ...: any): boolean
    local ok, n = appel(nom, sig, ...)
    return ok and n == true
end

-- Pourquoi ce personnage ne vendrait pas (nil : il vend).
local function hostile(ped: string, joueur_ped: string): string?
    if en_combat(ped, joueur_ped) then
        return "en combat avec le joueur"
    elseif vrai("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", ped, joueur_ped, true, true) then
        return "blessé par le joueur"
    elseif vrai("PLAYER::IS_PLAYER_FREE_AIMING_AT_ENTITY", "i32,h->b", 0, ped) then
        return "visé par le joueur"
    elseif vrai("PED::IS_PED_FLEEING", "h->b", ped) then
        return "en fuite"
    end
    local rel = relation(ped, joueur_ped)
    if rel ~= nil and rel >= RELATION_HOSTILE and rel ~= 255 then
        return "relation ennemie"
    end
    return nil
end

-- Une ligne au journal quand la réponse d'un gang change.
local function noter_raison(g: Gang, raison: string, ped: string, joueur_ped: string)
    if raisons_notees[g.nom] ~= raison then
        raisons_notees[g.nom] = raison
        log(string.format("%s : %s (relation %s)", g.nom, raison, tostring(relation(ped, joueur_ped))))
    end
end

-- ---------------------------------------------------------------------------------------------
-- L'invite d'achat
-- ---------------------------------------------------------------------------------------------
local PORTEE = 2.5 -- m
local invite: number? = nil
local vendeur: string? = nil
local chrono = 0.0
local pause = 0.0
local modeles_notes: { [string]: boolean } = {}

local function retirer()
    if invite ~= nil then
        Liste.retirer(invite)
        invite = nil
    end
    vendeur = nil
end

-- Quantité possédée d'un objet (nil : illisible).
local function possede(joueur_ped: string, objet: number): number?
    local ok, inv = appel("0x5C09919CEC2DCB5D", "h->i32", joueur_ped)
    if not ok or type(inv) ~= "number" or inv == 0 or inv == -1 then
        return nil
    end
    local okq, n = appel("0x0368842118780FA2", "i32,u32,b->i64", inv, objet, false)
    return if okq and type(n) == "number" and n >= 0 then n else nil
end

local function deposer(p: Produit, nombre: number): number
    local prec = vise.storage.get("request")
    local id = (if type(prec) == "table" and type(prec.id) == "number" then prec.id else 0) + 1
    vise.storage.set("request", {
        id = id, item = string.format("%08X", p.objet), count = nombre, price = p.prix, name = p.nom,
    })
    return id
end

local achat: { p: Produit, gang: string, avant: number, delai: number, id: number }? = nil

local function demander(p: Produit, gang: string, joueur_ped: string)
    local avant = possede(joueur_ped, p.objet)
    if avant == nil then
        log("inventaire illisible : achat annulé, rien n'est débité")
        return
    end
    local id = deposer(p, 1)
    achat = { p = p, gang = gang, avant = avant, delai = 3, id = id }
    log(string.format("demande %d : %s pour %d $ (possédés : %d)", id, p.nom, p.prix, avant))
end

local function suivre_achat(dt: number, joueur_ped: string)
    local a = achat
    if a == nil then
        return
    end
    a.delai -= dt
    local n = possede(joueur_ped, a.p.objet)
    if n ~= nil and n > a.avant then
        achat = nil
        local ok, reste = appel("VISE::_ADD_CASH", "u32,i64->i64", PORTEFEUILLE, -a.p.prix)
        log(string.format("achat %d : %s reçu (%d -> %d), %d $ débités, reste %s $", a.id, a.p.nom, a.avant, n,
            a.p.prix, if ok then tostring(reste) else "?"))
        pcall(vise.exports.call, "gangs.evenement", a.gang, "deal") -- mod Gangs, s'il est là
    elseif a.delai <= 0 then
        achat = nil
        deposer(a.p, 0)
        log(string.format("achat %d : %s non reçu, demande annulée, rien n'est débité", a.id, a.p.nom))
        notifier(string.format("The deal fell through: no %s, no charge.", a.p.nom))
    end
end

local function gang_de(ped: string): Gang?
    local m = modele(ped)
    return if m ~= nil then PAR_MODELE[m] else nil
end

-- La vente, sans animation (22/12 : passation de la main à la main retirée).
type Deal = { gang: Gang, p: Produit, t: number }
local deal: Deal? = nil

local function suivre_deal(dt: number, ped: string)
    local d = deal
    if d == nil then
        return
    end
    d.t += dt
    -- Une lecture trop basse est revérifiée pendant une seconde avant de refuser.
    local n = liquide()
    if n ~= nil and n >= d.p.prix then
        deal = nil
        demander(d.p, d.gang.nom, ped)
    elseif d.t >= 1 then
        deal = nil
        if n == nil then
            log("portefeuille illisible : vente annulée")
        else
            log(string.format("%s : pas assez de liquide pour %s (%d $ sur %d $)", d.gang.nom, d.p.nom, n, d.p.prix))
            notifier(string.format("Not enough cash: %s costs $%d.", d.p.nom, d.p.prix))
        end
    end
end

-- Note au journal le modèle d'un personnage visé (L2) qui n'est pas un vendeur connu (pour PTT Youngin$).
local function noter_cible(joueur_ped: string)
    local c = cible_du_joueur()
    if c == nil or c == joueur_ped then
        return
    end
    local m = modele(c)
    if m ~= nil and PAR_MODELE[m] == nil and not modeles_notes[m] then
        modeles_notes[m] = true
        local okg, groupe = appel("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", c)
        log(string.format("ciblé, pas un vendeur : modèle %s, groupe %s", m,
            if okg and type(groupe) == "number" then string.format("0x%08X", groupe) else "?"))
    end
end

log("prêt : " .. #GANGS .. " gangs vendeurs, un produit chacun")

vise.on_tick(function(dt: number)
    Liste.tick(dt)
    horloge += dt
    if pause > 0 then
        pause -= dt
    end
    local ped = joueur()
    if ped == nil then
        retirer()
        return
    end

    suivre_achat(dt, ped)
    suivre_deal(dt, ped)

    -- Appui sur l'invite : achat.
    local v = vendeur
    if invite ~= nil and v ~= nil and Liste.pressee(invite) then
        local g = gang_de(v)
        if g ~= nil and vivant(v) and hostile(v, ped) == nil then
            local produit = PRODUITS[g.vend]
            deal = { gang = g, p = produit, t = 0 }
        end
        retirer()
        pause = 0.8 -- l'invite revient aussitôt après pour en reprendre
        return
    end

    chrono += dt
    if chrono < 0.2 and not Liste.bascule then
        return
    end
    chrono = 0
    noter_cible(ped)

    if pause > 0 or achat ~= nil or deal ~= nil or recherche(ped) then
        retirer()
        return
    end

    -- Le vendeur le plus proche, à portée et vivant. Un membre en combat avec vous ou blessé par vous
    -- fâche tout son gang ; les autres signes ne valent que pour lui.
    local proches: { { ped: string, gang: Gang, d: number, raison: string? } } = {}
    for _, p in autour(ped) do
        local g = gang_de(p)
        if g ~= nil and vivant(p) then
            local raison = hostile(p, ped)
            if raison == "en combat avec le joueur" or raison == "blessé par le joueur" then
                rancunes[g.nom] = horloge + RANCUNE
            end
            table.insert(proches, { ped = p, gang = g, d = distance(p, ped), raison = raison })
        end
    end
    local meilleur: string? = nil
    local dmin = PORTEE
    local cible = if Liste.vise() then cible_du_joueur() else nil -- il faut le viser
    for _, c in proches do
        if c.d < PORTEE then
            local raison = c.raison
            if raison == nil and horloge < (rancunes[c.gang.nom] or 0) then
                raison = "gang fâché"
            end
            if raison ~= nil then
                noter_raison(c.gang, "ne vend pas, " .. raison, c.ped, ped)
            elseif c.ped == cible then
                meilleur, dmin = c.ped, c.d
            end
        end
    end
    if meilleur ~= nil and meilleur ~= vendeur then
        noter_raison(gang_de(meilleur) :: Gang, "vend", meilleur, ped)
    end
    if meilleur ~= vendeur then
        retirer()
        if meilleur ~= nil then
            local g = gang_de(meilleur) :: Gang
            local produit = PRODUITS[g.vend]
            local id, err = Liste.creer(string.format("BUY %s ($%d)", string.upper(produit.nom), produit.prix), Liste.ROND)
            if id ~= nil then
                invite, vendeur = id, meilleur
            else
                log("invite impossible : " .. tostring(err))
            end
        end
    elseif invite ~= nil and not Liste.existe(invite) then
        retirer() -- le jeu l'a retirée (sauvegarde chargée…) : refaite au prochain passage
    end
end)

if type(vise.on_unload) == "function" then
    vise.on_unload(function()
        retirer()
        Liste.rendre()
    end)
end
