/**
 * Minimal structured logging facade.
 *
 * `debug` and `info` are suppressed in production builds so that shipped bundles
 * do not narrate user activity. Never pass tokens, message content, or raw
 * identifiers as context.
 */

export type LogLevel = 'debug' | 'info' | 'warn' | 'error';

export type LogContext = Readonly<Record<string, unknown>>;

const levelWeight: Readonly<Record<LogLevel, number>> = {
  debug: 10,
  info: 20,
  warn: 30,
  error: 40,
};

const minimumLevel: LogLevel = import.meta.env.PROD ? 'warn' : 'debug';

function write(level: LogLevel, message: string, context?: LogContext): void {
  if (levelWeight[level] < levelWeight[minimumLevel]) {
    return;
  }

  const prefix = `[gsn] ${message}`;
  if (level === 'error') {
    console.error(prefix, context ?? '');
    return;
  }
  if (level === 'warn') {
    console.warn(prefix, context ?? '');
    return;
  }
  console.info(prefix, context ?? '');
}

export const logger = Object.freeze({
  debug: (message: string, context?: LogContext) => write('debug', message, context),
  info: (message: string, context?: LogContext) => write('info', message, context),
  warn: (message: string, context?: LogContext) => write('warn', message, context),
  error: (message: string, context?: LogContext) => write('error', message, context),
});
