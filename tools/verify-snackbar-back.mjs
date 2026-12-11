import { TYPESCRIPT_PATH, hostText } from './host-env.mjs';
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
const require=createRequire(import.meta.url),ts=require(TYPESCRIPT_PATH);
const text=fs.readFileSync('entry/src/main/ets/pages/Index.ets','utf8').replace('struct Index','class Index');
const tree=ts.createSourceFile('index.ts',text,ts.ScriptTarget.Latest,true),cls=tree.statements.find(s=>ts.isClassDeclaration(s)&&s.name?.text==='Index');
const methods=['notify','onBackPress','closeBookManagement','subpageOpen'].map(name=>cls.members.find(m=>ts.isMethodDeclaration(m)&&m.name.getText(tree)===name).getText(tree)).join('\n');
const constants=tree.statements.filter(ts.isVariableStatement).map(node=>node.getText(tree)).join('\n');
// Book management back handling lives in BookManagementPage and is registered with Index through onRegisterBack.
const bookText=fs.readFileSync('entry/src/main/ets/components/BookManagementPage.ets','utf8').replace('export struct BookManagementPage','class BookManagementPage');
const bookTree=ts.createSourceFile('book.ts',bookText,ts.ScriptTarget.Latest,true),bookCls=bookTree.statements.find(s=>ts.isClassDeclaration(s)&&s.name?.text==='BookManagementPage');
const bookMethods=['aboutToAppear','aboutToDisappear','back','measureBottomInset','restoreListScroll'].map(name=>bookCls.members.find(m=>ts.isMethodDeclaration(m)&&m.name.getText(bookTree)===name).getText(bookTree)).join('\n');
let style,icon,dismissed=0,loads=0;
class HdsSnackBar{dismiss(){dismissed++;}show(a,b,c,s){icon=a;style=s;}}
const context={exports:{},HdsSnackBar,SnackBarOperationType:{CLOSE_BUTTON_ONLY:1},LengthMetrics:{vp:value=>value},$r:x=>x,I18nText:{get:hostText}};
vm.runInNewContext(ts.transpileModule(constants+'\nclass Page{'+methods+'}exports.Page=Page;',{compilerOptions:{target:ts.ScriptTarget.ES2020}}).outputText,context);
const bookContext={exports:{},window:{getLastWindow:async()=>{throw Error("no window");}},setTimeout,clearTimeout};
vm.runInNewContext(ts.transpileModule('class Book{'+bookMethods+'}exports.Book=Book;',{compilerOptions:{target:ts.ScriptTarget.ES2020}}).outputText,bookContext);
const p=new context.exports.Page();Object.assign(p,{getUIContext:()=>({getFocusController:()=>({clearFocus(){}})}),supportPage:'',supportBackHandler:()=>false,bookManagementBackHandler:()=>false,dismissPrepaidNotice(){},loadLedger(){loads++;},showBookManagement:false,bookBusy:false});
const book=new bookContext.exports.Book();Object.assign(book,{busy:false,editing:false,startCreate:false,startBook:undefined,scroller:{scrollTo(){}},
  getUIContext:()=>({getFocusController:()=>({clearFocus(){}}),getHostContext:()=>({})}),
  onClose:()=>p.closeBookManagement(),onRegisterBack:handler=>{p.bookManagementBackHandler=handler;}});
book.aboutToAppear();
p.notify('删除成功');assert.equal(style.duration,3000);assert.equal(icon.icon,'sys.symbol.info_circle');assert.equal(style.keyboardDownAvoidHeight,108);
p.showDetail=true;p.notify('详情提示');assert.equal(style.keyboardDownAvoidHeight,undefined);p.showDetail=false;
p.showBookManagement=true;style.pressBackCallback();assert.equal(p.showBookManagement,false);assert.equal(loads,1);assert.equal(dismissed,3);
p.showBookManagement=true;book.editing=true;p.notify('提示');style.pressBackCallback();assert.equal(book.editing,false);assert.equal(p.showBookManagement,true);
book.busy=true;p.notify('提示');style.pressBackCallback();assert.equal(p.showBookManagement,true);
book.busy=false;p.showBookManagement=false;p.notify('提示');style.pressBackCallback();assert.equal(p.showBookManagement,false);
book.aboutToDisappear();p.showBookManagement=true;style.pressBackCallback();assert.equal(p.showBookManagement,false);
let supportBacks=0;p.supportPage='feedback';p.supportBackHandler=()=>{supportBacks++;return true;};p.notify('提示');style.pressBackCallback();assert.equal(supportBacks,1);assert.equal(p.supportPage,'feedback');
p.supportBackHandler=()=>false;style.pressBackCallback();assert.equal(p.supportPage,'');
console.log('PASS production SnackBar back callback: management returns, editor returns to list, busy guard preserved, root dismisses only');
