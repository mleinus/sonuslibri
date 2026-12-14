/// Where in the page the visitor is, kept after the address's "#" (the server answers
/// only "/", so a path of the page's own would not survive a reload).
const read = () => location.hash.replace(/^#\/?/, '')

class Route {
  path = $state(read())

  constructor() {
    addEventListener('hashchange', () => (this.path = read()))
  }

  /// The parts between slashes: "settings/tools" is ["settings", "tools"].
  get parts(): string[] {
    return this.path.split('/').filter(Boolean)
  }

  go(path: string) {
    location.hash = path ? `#/${path}` : ''
  }
}

export const route = new Route()
