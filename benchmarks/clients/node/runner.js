import { readFileSync } from 'node:fs';
import { isAbsolute } from 'node:path';
import { hrtime } from 'node:process';
import { Request } from 'tedious';
import { probe, workload } from './rows.js';

const warmups = 3;
const trials = 25;

function boundedDecimal(raw, low, high) {
  if (!/^\d+$/.test(raw)) throw new Error();
  const n = Number(raw);
  if (n < low || n > high) throw new Error();
  return n;
}

export function settings(env) {
  const { BLOOD_TEST_ROOT: root, BLOOD_TEST_PASSWORD: password,
          BLOOD_TEST_ROW_SQL: sql, BLOOD_TEST_ROW_PROBE: probeSql } = env;
  if (!root || !isAbsolute(root) || !password || !sql || !probeSql ||
      env.NODE_TLS_REJECT_UNAUTHORIZED === '0') throw new Error();
  return {
    sql, probeSql,
    observe: workload(env.BLOOD_TEST_ROW_CASE),
    config: {
      server: '127.0.0.1',
      authentication: { type: 'default', options: { userName: 'blood_app', password } },
      options: {
        appName: 'blood-compare',
        database: 'blood_lab',
        port: boundedDecimal(env.BLOOD_TEST_PORT, 1, 65535),
        packetSize: boundedDecimal(env.BLOOD_TEST_PACKET_SIZE, 512, 16383),
        encrypt: 'strict',
        vectorTypeSupport: env.BLOOD_TEST_ROW_CASE === 'Vector' ? 'v1' : 'off',
        serverName: 'localhost',
        trustServerCertificate: false,
        cryptoCredentialsDetails: { ca: readFileSync(root) },
        connectTimeout: 10_000,
        requestTimeout: 120_000,
        maxRetriesOnTransientErrors: 0,
        rowCollectionOnDone: false,
        rowCollectionOnRequestCompletion: false,
        useColumnNames: false
      }
    }
  };
}

function batch(sql, check) {
  const completion = Promise.withResolvers();
  let valid = true;
  let metadata = false;
  let done = false;
  let completed = false;
  let count = 0;
  const request = new Request(sql, error => {
    completed = !error;
  });
  request.on('error', () => { valid = false; });
  request.on('columnMetadata', fields => {
    valid &&= !metadata && check.columns(fields);
    metadata = true;
  });
  request.on('row', fields => {
    count++;
    valid &&= metadata && !done && count <= check.count && check.row(fields, count);
  });
  request.on('done', rowCount => {
    if (!metadata) return;
    if (rowCount !== undefined && rowCount !== count) valid = false;
    done = true;
  });
  // DONE can precede a late SQL error. Wait for the driver's final callback.
  request.once('requestCompleted', () => {
    completion.resolve(completed && valid && done && count === check.count);
  });
  return { request, completion: completion.promise };
}

export function cpuNanoseconds({ user, system }) {
  const ns = (user + system) * 1_000;
  if (!Number.isSafeInteger(ns) || user < 0 || system < 0 || ns <= 0) throw new Error();
  return ns;
}

export async function run(connection, job, stage) {
  let failed = false;
  let closing = false;
  const lost = Promise.withResolvers();
  const ended = Promise.withResolvers();
  const fail = () => {
    failed = true;
    lost.resolve(false);
  };
  connection.on('error', fail);
  // A SQL error can arrive while the provider still owns the request.
  // Wait for its completion callback before closing the connection.
  connection.on('errorMessage', () => { failed = true; });
  connection.once('end', () => {
    if (!closing) fail();
    ended.resolve();
  });

  async function execute(sql, check) {
    const { request, completion } = batch(sql, check);
    const terminal = Promise.race([completion, lost.promise]);
    const start = hrtime.bigint();
    connection.execSqlBatch(request);
    if (!await terminal || failed) throw new Error();
    const duration_ns = Number(hrtime.bigint() - start);
    if (!Number.isSafeInteger(duration_ns) || duration_ns < 1) throw new Error();
    return { duration_ns, rows: check.count, digest: check.result };
  }

  async function inspect() {
    const check = probe();
    await execute(job.probeSql, check);
    return check.result;
  }

  const samples = [];
  let initial;
  let cpu_ns;
  try {
    stage('open');
    const opened = new Promise(resolve => connection.connect(error => resolve(!error)));
    if (!await Promise.race([opened, lost.promise]) || failed) throw new Error();

    stage('initial probe');
    initial = await inspect();
    stage('warmup');
    for (let i = 0; i < warmups; i++) await execute(job.sql, job.observe());
    stage('measurement');
    const before = process.cpuUsage();
    for (let i = 0; i < trials; i++) samples.push(await execute(job.sql, job.observe()));
    cpu_ns = cpuNanoseconds(process.cpuUsage(before));
    stage('final probe');
    const final = await inspect();
    if (initial.session !== final.session || initial.protocol !== final.protocol ||
        initial.packet !== final.packet) throw new Error();
    stage('close');
  } finally {
    closing = true;
    connection.close();
    await ended.promise;
  }
  if (failed) throw new Error();
  return { ...initial, cpu_ns, samples };
}
