// Verify fixtures against the original mobile TypeScript implementation.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('../apps/limit-break/node_modules/typescript');
const root = path.resolve(__dirname, '..');
const source = fs.readFileSync(path.join(root, 'apps/limit-break/packages/core/src/types/index.ts'), 'utf8');
const compiled = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText;
const sandbox = { exports: {} };
vm.runInNewContext(compiled, sandbox);
const rows = fs.readFileSync(path.join(__dirname, 'fixtures/mobile-task-xp.csv'), 'utf8').trim().split(/\r?\n/).slice(1);
if (!rows.length) throw new Error('No XP fixtures found');
for (const row of rows) {
    const [difficulty, expected] = row.split(',').map(Number);
    const actual = sandbox.exports.calcXpFromDifficulty(difficulty);
    if (actual !== expected) throw new Error(`Difficulty ${difficulty}: expected ${expected}, got ${actual}`);
}
console.log(`${rows.length} original mobile XP fixtures passed`);
