import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { ROLES_KEY, type QueueRole } from '../decorators/roles.decorator.js';

const ALLOWED_ROLES: ReadonlySet<QueueRole> = new Set(['admin', 'employee']);

type AuthenticatedRequest = {
  user?: {
    role?: string;
  };
};

function isQueueRole(value: string): value is QueueRole {
  return ALLOWED_ROLES.has(value as QueueRole);
}

@Injectable()
export class RolesGuard implements CanActivate {
  constructor(private readonly reflector: Reflector) {}

  canActivate(context: ExecutionContext): boolean {
    const requiredRoles = this.reflector.getAllAndOverride<QueueRole[]>(
      ROLES_KEY,
      [context.getHandler(), context.getClass()],
    );

    if (!requiredRoles || requiredRoles.length === 0) {
      return true;
    }

    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();

    if (!request.user) {
      throw new UnauthorizedException('Authentication required');
    }

    const role = request.user.role;
    const allowed =
      role !== undefined && isQueueRole(role) && requiredRoles.includes(role);

    if (!allowed) {
      throw new ForbiddenException(
        `Requires one of the following roles: ${requiredRoles.join(', ')}`,
        { errorCode: 'FORBIDDEN_ROLE' },
      );
    }

    return true;
  }
}
