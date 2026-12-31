import {
  CanActivate,
  ExecutionContext,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtService } from '@nestjs/jwt';
import { PrismaService } from '../../prisma/prisma.service.js';
import { IS_PUBLIC_KEY } from '../decorators/public.decorator.js';

type JwtPayload = {
  sub?: string | number;
  tokenUse?: string;
};

type NormalizedJwtUser = {
  sub: string;
  employeeId?: number;
  role?: string;
};

type RequestWithAuth = {
  headers?: Record<string, string | string[] | undefined>;
  user?: NormalizedJwtUser;
};

type ActiveUserRow = {
  id: number;
  role: string;
  employee_id: number | null;
  is_active: boolean;
};

@Injectable()
export class JwtAuthGuard implements CanActivate {
  constructor(
    private readonly jwtService: JwtService,
    private readonly reflector: Reflector,
    private readonly prisma: PrismaService,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const isPublic = this.reflector.getAllAndOverride<boolean>(IS_PUBLIC_KEY, [
      context.getHandler(),
      context.getClass(),
    ]);
    if (isPublic) return true;

    const request = context.switchToHttp().getRequest<RequestWithAuth>();
    const authHeader = request.headers?.['authorization'];

    if (typeof authHeader !== 'string' || !authHeader.startsWith('Bearer ')) {
      throw new UnauthorizedException(
        'Missing or invalid Authorization header',
      );
    }

    const token = authHeader.slice(7).trim();
    if (!token) {
      throw new UnauthorizedException('Missing JWT token');
    }

    const secret = process.env.JWT_ACCESS_SECRET;
    if (!secret) {
      throw new UnauthorizedException('JWT access secret is not configured');
    }

    let payload: JwtPayload;
    try {
      payload = await this.jwtService.verifyAsync<JwtPayload>(token, {
        secret,
        algorithms: ['HS256'],
      });
    } catch {
      throw new UnauthorizedException('Invalid or expired token');
    }

    if (payload.tokenUse !== 'access') {
      throw new UnauthorizedException('Invalid access token');
    }

    const userId = this.parseUserId(payload.sub);
    if (userId === undefined) {
      throw new UnauthorizedException('Invalid access token subject');
    }

    const rows = await this.prisma.$queryRaw<ActiveUserRow[]>`
      SELECT * FROM fn_get_active_user(${userId})
    `;

    const account = rows[0];
    if (!account || !account.is_active) {
      throw new UnauthorizedException(
        'Account is inactive or no longer exists',
      );
    }

    request.user = {
      sub: String(account.id),
      employeeId: account.employee_id ?? undefined,
      role: account.role,
    };
    return true;
  }

  private parseUserId(raw: string | number | undefined): number | undefined {
    if (typeof raw === 'number') {
      return Number.isSafeInteger(raw) && raw > 0 ? raw : undefined;
    }
    if (typeof raw !== 'string' || !/^[1-9]\d*$/.test(raw)) {
      return undefined;
    }
    const value = Number(raw);
    return Number.isSafeInteger(value) ? value : undefined;
  }
}
