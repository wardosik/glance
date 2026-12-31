// Opt-in desktop regression. Run with a local Electron executable after
// building build/insert-test. No live capture, network or clipboard required.
const {app, BrowserWindow} = require('electron')
const {spawn} = require('node:child_process')
const path = require('node:path')
const assert = require('node:assert/strict')
app.setPath('userData', path.resolve('build/editor-profile'))
app.whenReady().then(async () => {
  if (!process.env.GLANCE_COLD_EDITOR) app.setAccessibilitySupportEnabled(true)
  const win = new BrowserWindow({width:330, height:124, x:6, y:80, show:false,
    webPreferences:{sandbox:true, contextIsolation:true}})
  await win.loadURL('data:text/html;charset=utf-8,' + encodeURIComponent(
    '<title>Glance insertion test</title><body style="font:14px system-ui"><div contenteditable="true" role="textbox">replace</div><input id="other"><input type="password" id="locked"><button>Test</button>'))
  win.show()
  app.focus({steal:true})
  win.focus()
  win.webContents.focus()
  const js = code => win.webContents.executeJavaScript(code)
  await js(`var d=document.querySelector('div'), submits=0;
    document.addEventListener("keydown",e=>{if(e.key==="Enter") submits++});
    d.focus(); document.execCommand("selectAll")`)
  await new Promise(resolve=>setTimeout(resolve,500))
  const driver = spawn(path.resolve('build/insert-test'),[String(process.pid)],{stdio:['pipe','pipe','inherit']})
  const lines = require('node:readline').createInterface({input:driver.stdout})
  const wait = ms => new Promise(resolve=>setTimeout(resolve,ms))
  const status = new Promise(resolve => driver.on('exit',resolve))
  const word = "QA 🌍 Москва 12:30. "
  let checked = 0
  for await (const step of lines) {
    await wait(70)
    if (step === 'batch') {
      const result = await js('d.textContent.replaceAll("\\xa0"," ")')
      assert.equal(result===word.repeat(100),true,'100 exact insertions with no dropped or duplicated words')
      await js('document.execCommand("selectAll")')
    } else if (step === 'long') {
      assert.equal(await js('d.textContent') === 'abcd'.repeat(800),true,'whole long selection replaced')
    } else if (step === 'move') await js('getSelection().collapse(d,0)')
    else if (step === 'switch') await js('other.focus()')
    else if (step === 'secure') await js('locked.focus()')
    else if (step === 'button') await js('document.querySelector("button").focus()')
    else if (step === 'verify') {
      assert.equal(await js('d.textContent === "abcd".repeat(800) && !other.value && !locked.value && !submits'),true)
    } else throw Error('Unexpected test stage')
    checked++
    driver.stdin.write('ok\n')
  }
  assert.equal(await status,0)
  assert.equal(checked,7)
  console.log('Electron insertion, focus, secure field and no-submit checks passed')
  app.exit(0)
}).catch(e=>{ console.error(e); app.exit(1) })
setTimeout(()=>app.exit(2),18000)
