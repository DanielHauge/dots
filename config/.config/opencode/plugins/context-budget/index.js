const maxInputTokens = 125_000;

export default {
  id: "context-budget",
  async setup(ctx) {
    await ctx.model.transform(({ list }) => {
      for (const model of list()) {
        if ((model.type ?? "chat") !== "chat") continue;
        const { limit } = model;
        const window = Math.min(limit.input || Infinity, limit.context || Infinity);
        if (window > maxInputTokens) limit.input = maxInputTokens;
      }
    });
  },
};
