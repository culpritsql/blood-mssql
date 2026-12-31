import { Connection } from 'tedious';
import { run, settings } from './runner.js';

let stage = 'configuration';
try {
  const job = settings(process.env);
  const report = await run(new Connection(job.config), job, label => { stage = label; });
  stage = 'report';
  process.stdout.write(JSON.stringify(report) + '\n');
} catch {
  // Never send provider diagnostics or server text to either output stream.
  process.stderr.write(stage + '\n');
  process.exitCode = 1;
}
