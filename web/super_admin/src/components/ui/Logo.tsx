import React from 'react';
import { brand } from '../../config/brand';

/** Square Splyzo launcher artwork for compact navigation and app identity. */
export const LogoMark: React.FC<{ size?: number; className?: string }> = ({ size = 44, className = '' }) => {
  return (
    <span
      role="img"
      aria-label={brand.name}
      className={`inline-flex shrink-0 items-center justify-center rounded-xl bg-[#f5f8fc] shadow-sm ${className}`}
      style={{ width: size, height: size }}
    ><img src="/brand/splyzo-logo.png" alt="" className="h-full w-full rounded-xl object-contain" /></span>
  );
};
