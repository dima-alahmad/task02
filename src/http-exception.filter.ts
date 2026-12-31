import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
  HttpStatus,
  Logger,
} from '@nestjs/common';
import type { Request, Response } from 'express';
import { getRequestId, resolveRequestId } from './common/request-context.js';

@Catch()
export class GlobalHttpExceptionFilter implements ExceptionFilter {
  private readonly logger = new Logger(GlobalHttpExceptionFilter.name);

  catch(exception: unknown, host: ArgumentsHost) {
    const ctx = host.switchToHttp();
    const response = ctx.getResponse<Response>();
    const request = ctx.getRequest<Request>();

    const requestId =
      getRequestId() ?? resolveRequestId(request.headers['x-request-id']);

    const status =
      exception instanceof HttpException
        ? exception.getStatus()
        : HttpStatus.INTERNAL_SERVER_ERROR;

    const exceptionResponse =
      exception instanceof HttpException ? exception.getResponse() : null;

    const isServerError = status >= HttpStatus.INTERNAL_SERVER_ERROR;
    let message: string | string[] = isServerError
      ? 'Internal server error'
      : 'Request failed';
    let errorCode: string | undefined;

    if (!isServerError) {
      if (typeof exceptionResponse === 'string') {
        message = exceptionResponse;
      } else if (
        typeof exceptionResponse === 'object' &&
        exceptionResponse !== null
      ) {
        const bodyObj = exceptionResponse as Record<string, unknown>;

        if (typeof bodyObj.message === 'string') {
          message = bodyObj.message;
        } else if (
          Array.isArray(bodyObj.message) &&
          bodyObj.message.every((item) => typeof item === 'string')
        ) {
          message = bodyObj.message;
        }

        if (typeof bodyObj.errorCode === 'string') {
          errorCode = bodyObj.errorCode;
        }
      }
    }

    const path = request.path ?? request.originalUrl;
    const rawExceptionMessage =
      exception instanceof Error ? exception.message : String(exception);
    const logMessage = `[${requestId}] ${request.method} ${path} -> ${status}: ${
      Array.isArray(message) ? message.join('; ') : message
    }${isServerError ? ` | cause: ${rawExceptionMessage}` : ''}`;

    if (isServerError) {
      this.logger.error(
        logMessage,
        exception instanceof Error ? exception.stack : undefined,
      );
    } else {
      this.logger.warn(logMessage);
    }

    if (!response.headersSent) {
      response.setHeader('X-Request-ID', requestId);
    }

    response.status(status).json({
      success: false,
      statusCode: status,
      requestId,
      ...(errorCode ? { errorCode } : {}),
      timestamp: new Date().toISOString(),
      path,
      message,
    });
  }
}
