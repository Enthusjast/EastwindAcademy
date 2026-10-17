/** Reproducible human-readable round logs; writes only under ignored .local/. */
import { mkdirSync, writeFileSync } from "node:fs";
import { loadContent } from "../src/db/seed.ts";
import { stats } from "../src/db/rewards.ts";
import { act, createBattle } from "../src/modules/battle/battle.rules.ts";
const content = loadContent();
const logs = (["tutorial", "standard"] as const).map((difficulty) => {
  let state = createBattle(
    `baseline-${difficulty}`,
    difficulty,
    content.characters
      .filter((c) => c.quality === "blue")
      .map((c) => stats(c, 0, 0)),
    content.skills,
  );
  const rounds: unknown[] = [];
  let cursor = 0;
  while (state.status === "active") {
    const round = state.round;
    while (state.status === "active" && state.round === round)
      state = act(state, "auto");
    rounds.push({
      round,
      status: state.status,
      dragonHp: state.dragon.hp,
      actors: state.actors.map((a) => ({
        characterId: a.characterId,
        hp: a.hp,
        cooldown: a.cooldown,
      })),
      events: state.events.slice(cursor),
    });
    cursor = state.events.length;
  }
  return {
    difficulty,
    initialTeam: "three blue level-one zero-star characters",
    policy: "skill when available, otherwise normal attack",
    result: state.status,
    finalRound: state.round,
    rounds,
  };
});
mkdirSync(".local/validation", { recursive: true });
writeFileSync(
  ".local/validation/battle-baseline.json",
  JSON.stringify(logs, null, 2) + "\n",
);
process.stdout.write(
  logs
    .map(
      (log) => `${log.difficulty}: ${log.result} in ${log.finalRound} rounds`,
    )
    .join("\n") + "\n",
);
