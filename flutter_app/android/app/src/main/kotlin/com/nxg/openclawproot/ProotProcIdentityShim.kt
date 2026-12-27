package com.junwan666.openclawzh

/**
 * JavaScript shim that gives OpenClaw a stable Linux boot identity and PID
 * namespace identity inside PRoot.
 *
 * PRoot cannot create a real PID namespace, so /proc/self/ns/pid (and
 * /proc/sys/kernel/random/boot_id on some Android ROMs) is missing or
 * unreadable. OpenClaw >= 2026.12 uses both to verify gateway/state lock
 * ownership; without a stable fallback it treats its own freshly written lock
 * as foreign and refuses to start or run sqlite-maintenance.
 *
 * Every process must observe the exact same values, hence constants.
 *
 * IMPORTANT: this text is embedded in a Kotlin raw string template, so it
 * must not contain a dollar sign (Kotlin string interpolation).
 */
object ProotProcIdentityShim {
    /** Valid lowercase UUID; OpenClaw validates locks with this regex. */
    const val BOOT_ID: String = "a1b2c3d4-e5f6-4718-893a-4b5c6d7e8f90"

    /** Content of /proc/self/ns/pid, matched against ^pid:\[(\d+)\]$. */
    const val PID_NAMESPACE: String = "pid:[4026531836]"

    /** Stable os.hostname(); gateway and install modes disagree on the host. */
    const val HOSTNAME: String = "localhost"

    val script: String = """
// ====================================================================
// 2b. /proc identity fallbacks - PRoot cannot expose boot_id or the PID
//     namespace link. OpenClaw's gateway state lock compares these values
//     and treats a lock whose owner cannot be verified as foreign.
//     Return stable constants so every process sees the same identity.
// ====================================================================
(function() {
  const procFs = require('fs');
  const PROOT_BOOT_ID = '$BOOT_ID';
  const PROOT_PID_NAMESPACE = '$PID_NAMESPACE';

  function isBootIdPath(p) {
    return String(p) === '/proc/sys/kernel/random/boot_id';
  }

  function isPidNamespacePath(p) {
    const s = String(p);
    if (s === '/proc/self/ns/pid' || s === '/proc/thread-self/ns/pid') {
      return true;
    }
    if (s.indexOf('/proc/') !== 0 || s.slice(-7) !== '/ns/pid') return false;
    const middle = s.slice(6, s.length - 7);
    if (middle.length === 0) return false;
    for (let i = 0; i < middle.length; i++) {
      const c = middle.charCodeAt(i);
      if (c < 48 || c > 57) return false;
    }
    return true;
  }

  function encodeValue(value, options) {
    let encoding = null;
    if (typeof options === 'string') encoding = options;
    else if (options && typeof options === 'object' && options.encoding) {
      encoding = options.encoding;
    }
    return encoding ? value : Buffer.from(value, 'utf8');
  }

  const origReadFileSync = procFs.readFileSync;
  procFs.readFileSync = function(p, options) {
    if (isBootIdPath(p)) return encodeValue(PROOT_BOOT_ID, options);
    if (isPidNamespacePath(p)) return encodeValue(PROOT_PID_NAMESPACE, options);
    return origReadFileSync.apply(procFs, arguments);
  };

  const origReadFile = procFs.readFile;
  procFs.readFile = function(p, options, cb) {
    if (typeof options === 'function') { cb = options; options = undefined; }
    let value = null;
    if (isBootIdPath(p)) value = PROOT_BOOT_ID;
    else if (isPidNamespacePath(p)) value = PROOT_PID_NAMESPACE;
    if (value !== null) {
      if (cb) process.nextTick(function() { cb(null, encodeValue(value, options)); });
      return;
    }
    return origReadFile.apply(procFs, arguments);
  };

  const origReadlinkSync = procFs.readlinkSync;
  procFs.readlinkSync = function(p, options) {
    if (isPidNamespacePath(p)) return PROOT_PID_NAMESPACE;
    return origReadlinkSync.apply(procFs, arguments);
  };

  const origReadlink = procFs.readlink;
  procFs.readlink = function(p, options, cb) {
    if (typeof options === 'function') { cb = options; options = undefined; }
    if (isPidNamespacePath(p)) {
      if (cb) process.nextTick(function() { cb(null, PROOT_PID_NAMESPACE); });
      return;
    }
    return origReadlink.apply(procFs, arguments);
  };

  if (procFs.promises) {
    const origPromisesReadFile = procFs.promises.readFile;
    procFs.promises.readFile = function(p, options) {
      if (isBootIdPath(p)) return Promise.resolve(encodeValue(PROOT_BOOT_ID, options));
      if (isPidNamespacePath(p)) return Promise.resolve(encodeValue(PROOT_PID_NAMESPACE, options));
      return origPromisesReadFile.apply(procFs.promises, arguments);
    };
    const origPromisesReadlink = procFs.promises.readlink;
    procFs.promises.readlink = function(p, options) {
      if (isPidNamespacePath(p)) return Promise.resolve(PROOT_PID_NAMESPACE);
      return origPromisesReadlink.apply(procFs.promises, arguments);
    };
  }
})();

""".trimIndent() + "\n"
}
