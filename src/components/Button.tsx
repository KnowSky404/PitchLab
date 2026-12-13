import { Slot } from "@radix-ui/react-slot";
import { cva, type VariantProps } from "class-variance-authority";
import type { ComponentProps } from "react";

// shadcn/ui Button, adapted to the local palette and touch targets.
const styles = cva("btn inline-flex items-center justify-center gap-2 font-semibold", {
  variants: {
    variant: { primary: "primary", outline: "outline-btn", ghost: "ghost", danger: "danger" },
  },
  defaultVariants: { variant: "primary" },
});
export function Button({
  variant,
  className,
  asChild,
  ...props
}: ComponentProps<"button"> & VariantProps<typeof styles> & { asChild?: boolean }) {
  const Component = asChild ? Slot : "button";
  return <Component data-slot="button" className={styles({ variant, className })} {...props} />;
}
