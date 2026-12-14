// Turns the built page (dist/) into one Swift source, so the program carries its page inside
// itself and building the program needs no Node. Run by `npm run build`.
import { readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join, relative, extname } from 'node:path'

const types = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.mp3': 'audio/mpeg',
  '.woff2': 'font/woff2',
}

function filesUnder(folder) {
  return readdirSync(folder, { withFileTypes: true })
    .flatMap((entry) => (entry.isDirectory() ? filesUnder(join(folder, entry.name)) : [join(folder, entry.name)]))
}

const lines = filesUnder('dist')
  .map((path) => [relative('dist', path).replaceAll('\\', '/'), path])
  .sort(([a], [b]) => (a < b ? -1 : 1))
  .map(([name, path]) => {
    const type = types[extname(name)]
    if (!type) throw new Error(`embed.mjs knows no type for ${name}`)
    return `        "${name}": WebFile(type: "${type}", base64: "${readFileSync(path).toString('base64')}"),`
  })

writeFileSync('../Sources/SonusLibriServer/WebFiles.swift', `// Made by web/embed.mjs from the built page (\`make web\`). Not edited by hand.

/// The web interface's files as the browser asks for them.
enum WebFiles {
    static let files: [String: WebFile] = [
${lines.join('\n')}
    ]
}
`)
console.log(`${lines.length} files into Sources/SonusLibriServer/WebFiles.swift`)
