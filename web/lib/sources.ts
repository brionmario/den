/** RequestChoice.sections in RequestList.swift and RequestList.kt does the same: change the three together. Choices by where they come from, in the order each place first shows up. The rest go last, under "Other". One section without a name when none says. */
export function bySource<T extends { source?: string }>(choices: T[]): { name: string; choices: T[] }[] {
  if (!choices.some((c) => c.source)) return [{ name: '', choices }]
  const by = new Map<string, T[]>()
  for (const c of choices) if (c.source) by.set(c.source, [...(by.get(c.source) ?? []), c])
  const rest = choices.filter((c) => !c.source)
  return [...[...by].map(([name, choices]) => ({ name, choices })), ...(rest.length ? [{ name: 'Other', choices: rest }] : [])]
}
