import { SetMetadata } from '@nestjs/common';

export type QueueRole = 'admin' | 'employee';

export const ROLES_KEY = 'roles';
export const Roles = (...roles: QueueRole[]) => SetMetadata(ROLES_KEY, roles);
