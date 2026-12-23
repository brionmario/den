import type { Metadata } from 'next';
import { Inter, Outfit } from 'next/font/google';
import { Provider } from '@/components/provider';
import { appName, siteUrl } from '@/lib/shared';
import './global.css';

const inter = Inter({ subsets: ['latin'], variable: '--font-inter' });
const outfit = Outfit({ subsets: ['latin'], variable: '--font-outfit' });

const description = 'Den plays the videos in a folder on your own computer, on your phone, tablet, TV and in a browser.';

export const metadata: Metadata = {
  metadataBase: new URL(siteUrl),
  title: { default: 'Den: your films, in every room of the house', template: `%s | ${appName}` },
  description,
  openGraph: { siteName: appName, type: 'website', images: [{ url: `${siteUrl}/img/og.jpg`, width: 1200, height: 630 }] },
  twitter: { card: 'summary_large_image' },
};

export default function Layout({ children }: LayoutProps<'/'>) {
  return (
    <html lang="en" className={`${inter.variable} ${outfit.variable}`} suppressHydrationWarning>
      <body className="flex min-h-screen flex-col">
        <Provider>{children}</Provider>
      </body>
    </html>
  );
}
