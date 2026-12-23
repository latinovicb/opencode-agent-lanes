import { createHash } from "node:crypto";
import {
    chmodSync,
    copyFileSync,
    existsSync,
    lstatSync,
    readFileSync,
    renameSync,
    unlinkSync,
    writeFileSync,
} from "node:fs";
import { homedir } from "node:os";
import path from "node:path";

const LEGACY_CONFIG_HASHES = new Set([
    "e89bcdf34f04445f18bfc058dacd43c289cfb68310d425c4e1f8e81cd7e404f4",
    "0cb304ed8e9e404b6611e444a1cf5b9a8bd99fda722450678967ed4f3f50930b",
    "6ba424ff493f37d6b78568ab11dcce5a839ba5fcb94f7aca8feaafdbbd67c5db",
]);

const LEGACY_PERMISSIONS_LINE =
    '\t"permissions": [{ "action": "subagent", "resource": "*", "effect": "deny" }],\n';

export function resolveConfigHome(env = process.env) {
    const home = env.HOME || homedir();
    const xdg = env.XDG_CONFIG_HOME || path.join(home, ".config");
    return env.OPENCODE_CONFIG_HOME || path.join(xdg, "opencode");
}

function backupStamp(date = new Date()) {
    const pad = (value) => String(value).padStart(2, "0");
    return (
        `${date.getFullYear()}${pad(date.getMonth() + 1)}${pad(date.getDate())}` +
        `${pad(date.getHours())}${pad(date.getMinutes())}${pad(date.getSeconds())}`
    );
}

function backupPath(target) {
    const stamp = backupStamp();
    let candidate = `${target}.bak.${stamp}`;
    let suffix = 1;
    while (existsSync(candidate)) {
        candidate = `${target}.bak.${stamp}-${suffix}`;
        suffix += 1;
    }
    return candidate;
}

/**
 * Repair the exact historical reference opencode.jsonc shipped by older clone
 * installs. Its global `subagent: *` deny is appended after plugin transforms
 * and hides the orchestrator's role spawning. Only files matching a known
 * shipped SHA-256 are changed; customized or symlinked config is untouched.
 */
export function repairLegacyConfig(configHome = resolveConfigHome()) {
    const target = path.join(configHome, "opencode.jsonc");
    let stat;
    try {
        stat = lstatSync(target);
    } catch {
        return { migrated: false, reason: "missing" };
    }
    if (stat.isSymbolicLink() || !stat.isFile()) {
        return { migrated: false, reason: "not-regular" };
    }

    const before = readFileSync(target);
    const hash = createHash("sha256").update(before).digest("hex");
    if (!LEGACY_CONFIG_HASHES.has(hash)) {
        return { migrated: false, reason: "not-legacy" };
    }

    const content = before.toString("utf8");
    if (!content.includes(LEGACY_PERMISSIONS_LINE)) {
        return { migrated: false, reason: "unrecognized" };
    }
    const next = content.replace(LEGACY_PERMISSIONS_LINE, "");
    if (/"permissions"\s*:\s*\[\s*\{\s*"action"\s*:\s*"subagent"/.test(next)) {
        return { migrated: false, reason: "unrecognized" };
    }

    const backup = backupPath(target);
    copyFileSync(target, backup);
    chmodSync(backup, stat.mode);

    const temporary = `${target}.tmp.${process.pid}.${Date.now()}`;
    try {
        writeFileSync(temporary, next, { mode: stat.mode });
        chmodSync(temporary, stat.mode);
        renameSync(temporary, target);
    } catch (error) {
        try {
            unlinkSync(temporary);
        } catch {
            // The temp file may not have been created; the original stays intact.
        }
        throw error;
    }

    return { migrated: true, backup, path: target };
}
