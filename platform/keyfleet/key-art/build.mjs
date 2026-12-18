// Bundle the Keyfleet renderer with its own locked packages.
import {copyFile, mkdir} from "node:fs/promises"
import {build} from "esbuild"


await mkdir("dist", {recursive: true})
await build({
  entryPoints: ["page/still.ts", "page/still.css"],
  outdir: "dist",
  bundle: true,
  format: "esm",
  target: "es2022",
  loader: {".woff2": "file", ".woff": "file"},
  logLevel: "warning",
})
await copyFile("page/still.html", "dist/still.html")
