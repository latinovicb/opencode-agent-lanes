import assert from "node:assert/strict";
import {
    chmodSync,
    copyFileSync,
    mkdirSync,
    mkdtempSync,
    readFileSync,
    readdirSync,
    rmSync,
    statSync,
    symlinkSync,
    writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { repairLegacyConfig } from "../plugin/legacy-config.mjs";

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const fixture = path.join(repo, "scripts/fixtures/legacy-opencode.jsonc");
const tmp = mkdtempSync(path.join(os.tmpdir(), "lanes-legacy-config-"));

try {
    // Exact historical reference config: sanitized in place, with a backup.
    const home = path.join(tmp, "legacy");
    mkdirSync(home);
    const target = path.join(home, "opencode.jsonc");
    copyFileSync(fixture, target);
    chmodSync(target, 0o600);
    const before = readFileSync(target);

    const result = repairLegacyConfig(home);
    assert.equal(result.migrated, true);
    assert.equal(result.path, target);
    assert.ok(result.backup && readFileSync(result.backup).equals(before));
    assert.equal(statSync(result.backup).mode & 0o777, 0o600);
    const after = readFileSync(target, "utf8");
    assert.ok(!after.includes('"permissions"'));
    assert.ok(after.includes('"default_agent": "orchestrator"'));
    assert.ok(after.includes('"subagent_depth": 1'));
    assert.equal(statSync(target).mode & 0o777, 0o600);

    const second = repairLegacyConfig(home);
    assert.equal(second.migrated, false);
    assert.equal(second.reason, "not-legacy");
    assert.equal(readdirSync(home).filter((name) => name.includes(".bak.")).length, 1);

    // Custom config carrying the deny is not touched.
    const customHome = path.join(tmp, "custom");
    mkdirSync(customHome);
    const custom = path.join(customHome, "opencode.jsonc");
    const customText = '{\n\t"permissions": [{ "action": "subagent", "resource": "*", "effect": "deny" }],\n}\n';
    writeFileSync(custom, customText);
    const customResult = repairLegacyConfig(customHome);
    assert.equal(customResult.migrated, false);
    assert.equal(customResult.reason, "not-legacy");
    assert.equal(readFileSync(custom, "utf8"), customText);
    assert.equal(readdirSync(customHome).filter((name) => name.includes(".bak.")).length, 0);

    // Symlinked config is not followed or replaced.
    const linkHome = path.join(tmp, "link");
    mkdirSync(linkHome);
    symlinkSync(fixture, path.join(linkHome, "opencode.jsonc"));
    const linkResult = repairLegacyConfig(linkHome);
    assert.equal(linkResult.migrated, false);
    assert.equal(linkResult.reason, "not-regular");

    assert.equal(repairLegacyConfig(path.join(tmp, "missing")).reason, "missing");
} finally {
    rmSync(tmp, { recursive: true, force: true });
}

console.log("legacy config migration test passed");
