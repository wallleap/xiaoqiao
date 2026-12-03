import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js');
const fontAttributes = new Map([['size', 'fontSize'], ['family', 'fontFamily'], ['weight', 'fontWeight'], ['style', 'fontStyle']]);

function objectFields(node) {
  const fields = new Map();
  if (node && ts.isObjectLiteralExpression(node)) {
    for (const property of node.properties) {
      if (ts.isPropertyAssignment(property)) { fields.set(property.name.getText(), property.initializer); }
    }
  }
  return fields;
}

function modifiers(node) {
  const attributes = new Map();
  let call = node;
  while (ts.isPropertyAccessExpression(call.parent) && call.parent.expression === call &&
    ts.isCallExpression(call.parent.parent) && call.parent.parent.expression === call.parent) {
    const access = call.parent;
    call = access.parent;
    attributes.set(access.name.text, call.arguments[0]);
  }
  return attributes;
}

function expression(node) {
  return node && ts.isStringLiteral(node) ? JSON.stringify(node.text) : node?.getText();
}

const paths = execFileSync('rg', ['--files', 'entry/src/main/ets', '-g', '*.ets'], { encoding: 'utf8' }).trim().split('\n').sort();
const failures = [];
let fieldsChecked = 0;
for (const path of paths) {
  const source = ts.createSourceFile(path, readFileSync(path, 'utf8'), ts.ScriptTarget.Latest, true, ts.ScriptKind.TS);
  function visit(node) {
    if (ts.isCallExpression(node) && ts.isIdentifier(node.expression) &&
      ['TextInput', 'TextArea', 'Search'].includes(node.expression.text) && objectFields(node.arguments[0]).has('placeholder')) {
      fieldsChecked++;
      const attributes = modifiers(node);
      const placeholder = objectFields(attributes.get('placeholderFont'));
      const input = node.expression.text === 'Search' ? objectFields(attributes.get('textFont')) :
        new Map([...fontAttributes].map(([style, modifier]) => [style, attributes.get(modifier)]));
      const mismatch = [...fontAttributes.keys()].filter((style) =>
        expression(placeholder.get(style)) !== expression(input.get(style)));
      if (mismatch.length > 0) {
        const { line } = source.getLineAndCharacterOfPosition(node.getStart(source));
        failures.push(`${path}:${line + 1} Placeholder font differs in ${mismatch.join(', ')}.`);
      }
    }
    ts.forEachChild(node, visit);
  }
  visit(source);
}
if (failures.length > 0) {
  console.error(failures.join('\n'));
  process.exitCode = 1;
} else {
  console.log(`PASS: placeholder and value font settings match across ${fieldsChecked} input and search fields.`);
}
