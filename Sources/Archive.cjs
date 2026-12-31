// The Mac client ships Node with zstd. Stream old rollouts once, never unpack to disk.
const fs = require('node:fs')
const { once } = require('node:events')
const { createZstdDecompress } = require('node:zlib')
const { pipeline } = require('node:stream/promises')
const token = Buffer.from('"type":"token_count"')
const start = Buffer.from('"type":"task_started"')

async function scan(file, index) {
  let left = Buffer.alloc(0), skip = false
  await pipeline(fs.createReadStream(file), createZstdDecompress({ chunkSize: 131072 }), async chunks => {
    for await (const chunk of chunks) {
      const buf = left.length ? Buffer.concat([left, chunk]) : chunk
      let pos = 0, end
      while ((end = buf.indexOf(10, pos)) >= 0) {
        if (!skip && end - pos < 16384) {
          const head = buf.subarray(pos, Math.min(end, pos + 144))
          if (head.includes(token) || head.includes(start)) {
            const row = buf.subarray(pos, end)
            if (row.includes('"type":"event_msg"') && !process.stdout.write(row.toString() + '\n')) {
              await once(process.stdout, 'drain')
            }
          }
        }
        pos = end + 1
        skip = false
      }
      if (buf.length - pos >= 16384) skip = true
      left = skip ? Buffer.alloc(0) : buf.subarray(pos)
    }
  })
  process.stdout.write('ok ' + index + '\n')
}
;(async () => {
  if (!createZstdDecompress) process.exit(1)
  for (const [i, file] of process.argv.slice(2).entries()) {
    process.stdout.write('file ' + i + '\n')
    try { await scan(file, i) } catch { process.exitCode = 1 }
  }
})()
