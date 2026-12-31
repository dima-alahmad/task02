import { Transform } from 'class-transformer';
import {
  IsDateString,
  IsInt,
  IsNotEmpty,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
  MinLength,
} from 'class-validator';

const PG_INT_MAX = 2_147_483_647;

function trimString(value: unknown): unknown {
  return typeof value === 'string' ? value.trim() : value;
}

function normalizeUsername(value: unknown): unknown {
  return typeof value === 'string' ? value.trim().toLowerCase() : value;
}

function integerStringToNumber(value: unknown): unknown {
  if (typeof value !== 'string') return value;
  const trimmed = value.trim();
  return /^\d+$/.test(trimmed) ? Number(trimmed) : value;
}

export class TakeTicketDto {
  @Transform(({ value }) => integerStringToNumber(value))
  @IsInt()
  @Min(1)
  @Max(PG_INT_MAX)
  serviceId!: number;

  @Transform(({ value }) => trimString(value))
  @IsString()
  @IsNotEmpty()
  @MaxLength(32)
  nationalId!: string;
}

export class WindowActionDto {
  @Transform(({ value }) => integerStringToNumber(value))
  @IsInt()
  @Min(1)
  @Max(PG_INT_MAX)
  windowId!: number;
}

export class CloseDayDto {
  @IsOptional()
  @Transform(({ value }) => trimString(value))
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  @IsDateString({ strict: true })
  date?: string;
}

export class CreateEmployeeDto {
  @Transform(({ value }) => trimString(value))
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  name!: string;

  @Transform(({ value }) => normalizeUsername(value))
  @IsString()
  @IsNotEmpty()
  @MaxLength(64)
  username!: string;

  @IsString()
  @IsNotEmpty()
  @MinLength(12)
  @MaxLength(256)
  password!: string;

  @Transform(({ value }) => integerStringToNumber(value))
  @IsInt()
  @Min(1)
  @Max(PG_INT_MAX)
  serviceId!: number;

  @IsOptional()
  @Transform(({ value }) => trimString(value))
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  @IsDateString({ strict: true })
  hireDate?: string;
}

export class AssignEmployeeDto {
  @Transform(({ value }) => integerStringToNumber(value))
  @IsInt()
  @Min(1)
  @Max(PG_INT_MAX)
  employeeId!: number;

  @Transform(({ value }) => integerStringToNumber(value))
  @IsInt()
  @Min(1)
  @Max(PG_INT_MAX)
  serviceId!: number;
}

export interface JwtUser {
  sub: string;
  role: 'employee' | 'admin';
  employeeId?: number;
}
