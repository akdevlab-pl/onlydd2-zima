/*
 * KlasykCS.pl - Bombki choinkowe zamiast granatow (swieta)
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Zmienia tylko wyglad: HE, flash i smoke wygladaja jak bombki, a dzialaja
 * dokladnie tak samo (obrazenia, oslepienie, dym, zakup, odbijanie).
 * Rodzaj poznaje sie po kolorze: HE = czerwona, flash = niebieska, smoke = zielona.
 *
 * Dodatek: licznik trafien. Bombka, ktora uderzy prosto w przeciwnika,
 * liczy sie do rankingu mapy (/bombki).
 *
 * pev_model granatu zostaje bez zmian (podmieniany jest tylko modelindex),
 * bo po nazwie modelu poznaja granaty klasykcs_dodatki, modul csx i boty YaPB.
 *
 * Wymaga: AMX Mod X 1.10, moduly: cstrike, fakemeta, hamsandwich
 */

#include <amxmodx>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>

#define PLUGIN  "KlasykCS Sniezki"
#define VERSION "1.1"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"

#define MAX_ENTS 2048
#define XO_WEAPON 4
#define m_pPlayer 41

enum { S_NONE = 0, S_HE, S_FLASH, S_SMOKE, S_TYPES };

new const g_WpnName[S_TYPES][] = { "", "weapon_hegrenade", "weapon_flashbang", "weapon_smokegrenade" };
new const g_OldModel[S_TYPES][] = { "", "models/w_hegrenade.mdl", "models/w_flashbang.mdl", "models/w_smokegrenade.mdl" };
new const g_ViewModel[S_TYPES][] = {
	"", "models/klasykcs/v_bombka_he.mdl", "models/klasykcs/v_bombka_flash.mdl", "models/klasykcs/v_bombka_smoke.mdl"
};
new const g_HandModel[]  = "models/klasykcs/p_bombka.mdl";
new const g_WorldModel[] = "models/klasykcs/w_bombka.mdl";
new const g_SnowSprite[] = "sprites/klasykcs/klasyk_snieg.spr";
new const g_HitSound[]   = "player/pl_snow1.wav";

new const g_TrailColor[S_TYPES][3] = { { 0, 0, 0 }, { 255, 50, 50 }, { 80, 190, 255 }, { 60, 220, 80 } };

new bool:g_Files = true;
new g_World, g_Snow, g_Trail;
new g_ViewStr[S_TYPES], g_HandStr;

new g_Type[MAX_ENTS + 1];        // rodzaj sniezki w locie
new bool:g_Hit[MAX_ENTS + 1];    // ta sniezka juz kogos trafila
new g_Hits[33];
new g_MaxPlayers;

new cvOn, cvTypes, cvTrail, cvHits;

public plugin_precache()
{
	for (new i = S_HE; i < S_TYPES; i++) need_file(g_ViewModel[i]);
	need_file(g_HandModel);
	need_file(g_WorldModel);
	need_file(g_SnowSprite);
	if (!g_Files) return;

	for (new i = S_HE; i < S_TYPES; i++)
	{
		precache_model(g_ViewModel[i]);
		g_ViewStr[i] = engfunc(EngFunc_AllocString, g_ViewModel[i]);
	}
	precache_model(g_HandModel);
	g_HandStr = engfunc(EngFunc_AllocString, g_HandModel);
	g_World = precache_model(g_WorldModel);
	g_Snow  = precache_model(g_SnowSprite);
	g_Trail = precache_model("sprites/laserbeam.spr");
	precache_sound(g_HitSound);
}

need_file(const file[])
{
	if (file_exists(file, true)) return;
	log_amx("[Sniezki] Brak pliku %s, granaty zostaja zwykle.", file);
	g_Files = false;
}

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	if (!g_Files) return;

	cvOn    = register_cvar("klasyk_sniezki", "1");
	cvTypes = register_cvar("klasyk_sniezki_typy", "hfs");  // h = HE, f = flash, s = smoke
	cvTrail = register_cvar("klasyk_sniezki_smuga", "1");
	cvHits  = register_cvar("klasyk_sniezki_trafienia", "1");

	for (new i = S_HE; i < S_TYPES; i++)
		RegisterHam(Ham_Item_Deploy, g_WpnName[i], "fw_Deploy", 1);
	RegisterHam(Ham_Touch, "grenade", "fw_Touch", 0);
	RegisterHam(Ham_Think, "grenade", "fw_Think", 1);
	register_forward(FM_SetModel, "fw_SetModel", 1);

	register_clcmd("say /bombki", "cmd_Top");
	register_clcmd("say_team /bombki", "cmd_Top");
	register_clcmd("say /sniezki", "cmd_Top");
	register_clcmd("say /śnieżki", "cmd_Top");
	register_clcmd("say_team /sniezki", "cmd_Top");
	register_clcmd("say_team /śnieżki", "cmd_Top");

	g_MaxPlayers = get_maxplayers();
}

public client_putinserver(id)   g_Hits[id] = 0;
public client_disconnected(id)  g_Hits[id] = 0;

bool:type_on(type)
{
	if (!get_pcvar_num(cvOn)) return false;
	new types[8];
	get_pcvar_string(cvTypes, types, charsmax(types));
	return contain(types, type == S_HE ? "h" : type == S_FLASH ? "f" : "s") != -1;
}

/* ---------------- Sniezka w rece ---------------- */

public fw_Deploy(wpn)
{
	if (pev_valid(wpn) != 2) return;

	new id = get_pdata_cbase(wpn, m_pPlayer, XO_WEAPON);
	if (id < 1 || id > g_MaxPlayers || !is_user_alive(id)) return;
	if (cs_get_user_shield(id)) return;   // z tarcza zostaje model z gry

	new type;
	switch (cs_get_weapon_id(wpn))
	{
		case CSW_HEGRENADE:    type = S_HE;
		case CSW_FLASHBANG:    type = S_FLASH;
		case CSW_SMOKEGRENADE: type = S_SMOKE;
		default: return;
	}
	if (!type_on(type)) return;

	set_pev_string(id, pev_viewmodel2, g_ViewStr[type]);
	set_pev_string(id, pev_weaponmodel2, g_HandStr);
}

/* ---------------- Sniezka w locie i na ziemi ---------------- */

public fw_SetModel(ent, const model[])
{
	if (ent <= g_MaxPlayers || ent > MAX_ENTS || !pev_valid(ent)) return FMRES_IGNORED;

	new cls[16];
	pev(ent, pev_classname, cls, charsmax(cls));
	new bool:thrown = bool:equal(cls, "grenade");
	if (!thrown && !equal(cls, "weaponbox")) return FMRES_IGNORED;

	g_Type[ent] = S_NONE;
	g_Hit[ent] = false;

	new type = S_NONE;
	for (new i = S_HE; i < S_TYPES; i++)
		if (equal(model, g_OldModel[i])) type = i;
	if (type == S_NONE || !type_on(type)) return FMRES_IGNORED;

	// tylko wyglad: nazwa modelu i wymiary zostaja z granatu
	set_pev(ent, pev_modelindex, g_World);
	set_pev(ent, pev_skin, type - S_HE);
	if (!thrown) return FMRES_IGNORED;

	g_Type[ent] = type;
	if (get_pcvar_num(cvTrail))
	{
		message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
		write_byte(TE_BEAMFOLLOW);
		write_short(ent);
		write_short(g_Trail);
		write_byte(4);     // zycie 0,4 s
		write_byte(2);     // szerokosc
		write_byte(g_TrailColor[type][0]);
		write_byte(g_TrailColor[type][1]);
		write_byte(g_TrailColor[type][2]);
		write_byte(130);
		message_end();
	}
	return FMRES_IGNORED;
}

// HE i flash po wybuchu dostaja EF_NODRAW: wtedy rozprysk sniegu
public fw_Think(ent)
{
	if (ent > MAX_ENTS || !g_Type[ent] || !pev_valid(ent)) return;
	if (!(pev(ent, pev_effects) & EF_NODRAW)) return;

	new Float:o[3];
	pev(ent, pev_origin, o);
	snow_burst(o, g_Type[ent] == S_HE ? 24 : 12, 30);
	g_Type[ent] = S_NONE;
}

snow_burst(const Float:o[3], count, speed)
{
	engfunc(EngFunc_MessageBegin, MSG_PVS, SVC_TEMPENTITY, o, 0);
	write_byte(TE_SPRITETRAIL);
	engfunc(EngFunc_WriteCoord, o[0]);
	engfunc(EngFunc_WriteCoord, o[1]);
	engfunc(EngFunc_WriteCoord, o[2] + 8.0);
	engfunc(EngFunc_WriteCoord, o[0]);
	engfunc(EngFunc_WriteCoord, o[1]);
	engfunc(EngFunc_WriteCoord, o[2] + 40.0);
	write_short(g_Snow);
	write_byte(count);
	write_byte(8);      // zycie
	write_byte(4);      // skala 0,4
	write_byte(speed);
	write_byte(speed / 2);
	message_end();
}

/* ---------------- Trafienia ---------------- */

public fw_Touch(ent, other)
{
	if (ent > MAX_ENTS || !g_Type[ent] || g_Hit[ent] || !pev_valid(ent)) return HAM_IGNORED;
	if (other < 1 || other > g_MaxPlayers || !is_user_alive(other)) return HAM_IGNORED;

	new id = pev(ent, pev_owner);
	if (id < 1 || id > g_MaxPlayers || id == other || !is_user_connected(id)) return HAM_IGNORED;
	if (cs_get_user_team(id) == cs_get_user_team(other)) return HAM_IGNORED;

	// lezaca albo toczaca sie sniezka sie nie liczy
	new Float:v[3];
	pev(ent, pev_velocity, v);
	if (vector_length(v) < 150.0) return HAM_IGNORED;

	g_Hit[ent] = true;

	new Float:o[3];
	pev(ent, pev_origin, o);
	snow_burst(o, 8, 15);
	emit_sound(other, CHAN_BODY, g_HitSound, 0.8, ATTN_NORM, 0, PITCH_NORM);

	if (!get_pcvar_num(cvHits) || is_user_bot(id) || is_user_bot(other)) return HAM_IGNORED;

	g_Hits[id]++;
	new a[32], b[32];
	get_user_name(id, a, charsmax(a));
	get_user_name(other, b, charsmax(b));
	client_print_color(id, other, "%s Prosto w cel! ^3%s^1 dostaje Twoją bombką. Trafienia na tej mapie: ^4%d^1.", TAG, b, g_Hits[id]);
	client_print_color(other, id, "%s ^3%s^1 trafia Cię bombką!", TAG, a);
	return HAM_IGNORED;
}

public cmd_Top(id)
{
	new bool:used[33], line[160], len;
	for (new place = 1; place <= 3; place++)
	{
		new best = 0;
		for (new i = 1; i <= g_MaxPlayers; i++)
			if (is_user_connected(i) && !used[i] && g_Hits[i] > 0 && (!best || g_Hits[i] > g_Hits[best])) best = i;
		if (!best) break;
		used[best] = true;

		new name[32];
		get_user_name(best, name, charsmax(name));
		len += formatex(line[len], charsmax(line) - len, "%s%d. %s (%d)", place > 1 ? ", " : "", place, name, g_Hits[best]);
	}
	if (len) client_print_color(id, print_team_default, "%s Trafienia bombką na tej mapie: ^4%s", TAG, line);
	else client_print_color(id, print_team_default, "%s Nikt jeszcze nikogo nie trafił bombką. Rzuć pierwszy!", TAG);
	client_print_color(id, print_team_default, "%s Bombka: ^4czerwona^1 = HE, ^4niebieska^1 = flash, ^4zielona^1 = smoke. Działają jak zwykłe granaty.", TAG);
	return PLUGIN_CONTINUE;
}
