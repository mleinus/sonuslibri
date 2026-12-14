import type { SetupView } from './types'

export type SetupStep = SetupView['steps'][number]

/// The steps to walk through, in the server's order. Who may use the page comes first while
/// it is undecided (the server answers little else until then) and is left out once chosen.
export function setupSteps(view: SetupView): SetupStep[] {
  const rest = view.steps.filter((step) => step !== 'access')
  return view.access.needed && view.access.choice === null ? ['access', ...rest] : rest
}

/// Setup can't be finished while a folder SonusLibri has to write to can't be written.
export function blocked(view: SetupView): boolean {
  return view.folders.folders.some((folder) => folder.mustWrite && !folder.canWrite)
}
