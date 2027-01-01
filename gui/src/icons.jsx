const Icon = ({ children }) => (
  <svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{children}</svg>
);
export const Plus = () => <Icon><path d="M8 3v10M3 8h10" /></Icon>;
export const Pencil = () => <Icon><path d="M10.5 3.2l2.3 2.3L6 12.3l-3 .7.7-3z" /></Icon>;
export const Chevron = () => <Icon><path d="M2.5 5.5h9M9 3l2.5 2.5L9 8M13.5 10.5h-9M7 8l-2.5 2.5L7 13" /></Icon>;
export const Tick = () => <Icon><path d="M3 8.5l3.2 3.2L13 4.8" /></Icon>;
