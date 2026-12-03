import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const ts = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js');

function isRawStringResource(node) {
  if (ts.isCallExpression(node)) {
    const [name] = node.arguments;
    return ts.isIdentifier(node.expression) && node.expression.text === '$r' &&
      name !== undefined && ts.isStringLiteral(name) && name.text.startsWith('app.string.');
  }
  if (ts.isParenthesizedExpression(node)) {
    return isRawStringResource(node.expression);
  }
  if (ts.isConditionalExpression(node)) {
    return isRawStringResource(node.whenTrue) || isRawStringResource(node.whenFalse);
  }
  if (ts.isBinaryExpression(node) && [
    ts.SyntaxKind.BarBarToken, ts.SyntaxKind.AmpersandAmpersandToken, ts.SyntaxKind.QuestionQuestionToken,
  ].includes(node.operatorToken.kind)) {
    return isRawStringResource(node.left) || isRawStringResource(node.right);
  }
  return false;
}

const files = execFileSync('rg', ['--files', 'entry/src/main/ets', '-g', '*.ets'], { encoding: 'utf8' })
  .trim().split('\n').sort();
const violations = [];

for (const path of files) {
  const source = ts.createSourceFile(path, readFileSync(path, 'utf8'), ts.ScriptTarget.Latest, true, ts.ScriptKind.TS);
  function visit(node) {
    const concatenation = ts.isBinaryExpression(node) && node.operatorToken.kind === ts.SyntaxKind.PlusToken &&
      (isRawStringResource(node.left) || isRawStringResource(node.right));
    const interpolation = ts.isTemplateSpan(node) && isRawStringResource(node.expression);
    const conversion = ts.isCallExpression(node) && ts.isIdentifier(node.expression) && node.expression.text === 'String' &&
      node.arguments.some(isRawStringResource);
    if (concatenation || interpolation || conversion) {
      const { line } = source.getLineAndCharacterOfPosition(node.getStart(source));
      violations.push(`${path}:${line + 1} Resolve the string resource before converting or concatenating it.`);
    }
    ts.forEachChild(node, visit);
  }
  visit(source);
}

if (violations.length > 0) {
  console.error(violations.join('\n'));
  process.exitCode = 1;
} else {
  console.log(`PASS: no inline string resources coerced to text in ${files.length} ArkTS files.`);
}
