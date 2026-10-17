import type { Context, CharacterDefinition } from "../context.ts";
import type { Character } from "@eastwind/shared";
export function levelFromXp(xp: number): number {
  let level = 1,
    used = 0;
  while (level < 10 && xp >= used + 40 + (level - 1) * 20) {
    used += 40 + (level - 1) * 20;
    level++;
  }
  return level;
}
export function stats(
  def: CharacterDefinition,
  xp: number,
  stars: number,
): Character {
  const level = levelFromXp(xp);
  return {
    ...def,
    xp,
    level,
    stars,
    fragments: 0,
    hp: Math.round(
      (def.hp + (level - 1) * (def.growth?.hp ?? 8)) * (1 + stars * 0.05),
    ),
    attack: Math.round(
      (def.attack + (level - 1) * (def.growth?.attack ?? 2)) *
        (1 + stars * 0.05),
    ),
    defense: def.defense + (level - 1) * (def.growth?.defense ?? 1),
  };
}
export function grantXp(
  ctx: Context,
  userId: string,
  team: string[],
  amount: number,
) {
  for (const cid of team)
    ctx.db.run(
      "UPDATE player_characters SET xp=MIN(1080,xp+?) WHERE user_id=? AND character_id=?",
      amount,
      userId,
      cid,
    );
}
