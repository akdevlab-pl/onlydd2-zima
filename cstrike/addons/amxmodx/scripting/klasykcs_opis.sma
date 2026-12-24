/*
 * KlasykCS.pl - Opis gry: tekst w kolumnie "Game" na liscie serwerow
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 * Wymaga: AMX Mod X 1.10, modul: fakemeta
 * Ustawienie: klasyk_opis_gry "ONLY DD2 CLASSIC" (puste = zwykly "Counter-Strike")
 */

#include <amxmodx>
#include <fakemeta>

new cvOpis;
new g_Opis[64];

public plugin_init()
{
	register_plugin("KlasykCS Opis gry", "1.0", "AK-DeVLab");
	cvOpis = register_cvar("klasyk_opis_gry", "ONLY DD2 CLASSIC");
	register_forward(FM_GetGameDescription, "fw_GetGameDescription");
}

public fw_GetGameDescription()
{
	get_pcvar_string(cvOpis, g_Opis, charsmax(g_Opis));
	if (!g_Opis[0])
		return FMRES_IGNORED;

	forward_return(FMV_STRING, g_Opis);
	return FMRES_SUPERCEDE;
}
