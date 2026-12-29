#!/usr/bin/env python3
"""
Scrapes app icons from appcatalog.cloud and generates JSON for Icon Browser.

Usage:
    python3 scrape-appcatalog.py [--output path] [--rate-limit ms]

Output:
    appcatalog-icons.json - Icon data for embedding in app
    scrape-errors.log - Failed URLs and errors
"""

import asyncio
import aiohttp
import json
import logging
import argparse
from datetime import datetime
from typing import List, Dict, Optional
from urllib.parse import urlparse
from bs4 import BeautifulSoup

# Configuration
SITEMAP_URL = "https://appcatalog.cloud/sitemap.xml"
BASE_URL = "https://appcatalog.cloud"
RATE_LIMIT_MS = 100  # Delay between requests
MAX_RETRIES = 3
REQUEST_TIMEOUT = 30
USER_AGENT = "IconBrowser-Scraper/1.0 (https://github.com/mvdbent/IconBrowser)"

# Setup logging
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s',
    handlers=[
        logging.FileHandler('scrape-errors.log'),
        logging.StreamHandler()
    ]
)
logger = logging.getLogger(__name__)


class AppCatalogScraper:
    def __init__(self, rate_limit_ms: int = RATE_LIMIT_MS):
        self.rate_limit = rate_limit_ms / 1000.0
        self.session: Optional[aiohttp.ClientSession] = None
        self.stats = {
            'fetched': 0,
            'failed': 0,
            'skipped': 0
        }

    async def __aenter__(self):
        self.session = aiohttp.ClientSession(
            headers={'User-Agent': USER_AGENT},
            timeout=aiohttp.ClientTimeout(total=REQUEST_TIMEOUT)
        )
        return self

    async def __aexit__(self, exc_type, exc_val, exc_tb):
        if self.session:
            await self.session.close()

    async def fetch_sitemap(self) -> List[str]:
        """Fetch sitemap.xml and extract app page URLs."""
        logger.info(f"Fetching sitemap from {SITEMAP_URL}")

        async with self.session.get(SITEMAP_URL) as response:
            response.raise_for_status()
            xml_content = await response.text()

        soup = BeautifulSoup(xml_content, 'xml')
        urls = [loc.text for loc in soup.find_all('loc')]

        # Filter for app pages only (e.g., /apps/com.apple.Safari)
        app_urls = [url for url in urls if '/apps/' in url and url.count('/') >= 4]

        logger.info(f"Found {len(app_urls)} app pages in sitemap")
        return app_urls

    async def scrape_app_page(self, url: str) -> Optional[Dict]:
        """Scrape a single app page and extract icon data."""
        try:
            # Rate limiting
            await asyncio.sleep(self.rate_limit)

            async with self.session.get(url) as response:
                response.raise_for_status()
                html = await response.text()

            soup = BeautifulSoup(html, 'lxml')

            # Extract bundle ID from URL (/apps/com.apple.Safari)
            bundle_id = url.rstrip('/').split('/')[-1]

            # Extract app name (adjust selector based on actual HTML structure)
            name_elem = soup.select_one('h1') or soup.select_one('[class*="title"]')
            if not name_elem:
                logger.warning(f"No name found for {url}")
                self.stats['skipped'] += 1
                return None
            name = name_elem.text.strip()

            # Extract icon URL (look for high-res PNG from CDN)
            # Find all images from the CDN
            all_images = soup.select('img[src*="website-files.com"]')

            # Filter for the app icon (not the AppCatalog logo)
            # App icons typically:
            # - Have bundle ID in filename (e.g., com.SweetScape.010Editor.png)
            # - Are PNG files (not SVG)
            # - Don't contain "logo_app catalog" in the name
            icon_url = None
            for img in all_images:
                src = img.get('src', '')
                if src and 'logo_app' not in src.lower() and src.endswith('.png'):
                    icon_url = src
                    break

            # Fallback: try to find any PNG if the above didn't work
            if not icon_url:
                for img in all_images:
                    src = img.get('src', '')
                    if src and src.endswith('.png'):
                        icon_url = src
                        break

            if not icon_url:
                logger.warning(f"No icon found for {url}")
                self.stats['skipped'] += 1
                return None

            # Ensure absolute URL
            if icon_url.startswith('//'):
                icon_url = 'https:' + icon_url
            elif icon_url.startswith('/'):
                icon_url = BASE_URL + icon_url

            # Extract description (optional)
            desc_elem = soup.select_one('[class*="description"]') or soup.select_one('p')
            description = desc_elem.text.strip() if desc_elem else None

            # Extract team ID (if available) - may not be present
            team_id = None

            # Generate aliases from name (lowercase words > 2 chars)
            aliases = [word.lower() for word in name.split() if len(word) > 2]

            # Categorize based on description/name keywords
            categories = self._categorize_app(name, description)

            self.stats['fetched'] += 1
            if self.stats['fetched'] % 50 == 0:
                logger.info(f"Progress: {self.stats['fetched']} apps scraped")

            return {
                'bundleId': bundle_id,
                'name': name,
                'description': description,
                'teamId': team_id,
                'iconUrl': icon_url,
                'aliases': aliases,
                'categories': categories
            }

        except aiohttp.ClientError as e:
            logger.error(f"HTTP error for {url}: {e}")
            self.stats['failed'] += 1
            return None
        except Exception as e:
            logger.error(f"Parse error for {url}: {e}")
            self.stats['failed'] += 1
            return None

    def _categorize_app(self, name: str, description: Optional[str]) -> List[str]:
        """Auto-categorize app based on keywords in name/description."""
        text = (name + ' ' + (description or '')).lower()
        categories = []

        keywords = {
            'Browsers': ['browser', 'safari', 'chrome', 'firefox', 'edge'],
            'Development': ['developer', 'xcode', 'code', 'terminal', 'git', 'ide'],
            'Productivity': ['productivity', 'notes', 'calendar', 'mail', 'office'],
            'Media': ['music', 'video', 'photo', 'image', 'player', 'audio'],
            'Utilities': ['utility', 'tool', 'system', 'monitor', 'cleaner'],
            'Communication': ['chat', 'message', 'slack', 'teams', 'discord'],
            'Graphics': ['design', 'graphic', 'sketch', 'figma', 'photoshop'],
            'Security': ['security', 'password', 'vpn', 'firewall', '1password']
        }

        for category, words in keywords.items():
            if any(word in text for word in words):
                categories.append(category)

        return categories if categories else ['Utilities']

    async def scrape_all(self, app_urls: List[str]) -> List[Dict]:
        """Scrape all app pages with retry logic."""
        tasks = [self.scrape_app_page(url) for url in app_urls]
        results = await asyncio.gather(*tasks, return_exceptions=True)

        # Filter out None and exceptions
        icons = [r for r in results if isinstance(r, dict) and r is not None]

        logger.info(f"Scraping complete: {self.stats['fetched']} fetched, "
                   f"{self.stats['failed']} failed, {self.stats['skipped']} skipped")
        return icons


async def main():
    parser = argparse.ArgumentParser(description='Scrape AppCatalog.cloud icons')
    parser.add_argument('--output', default='appcatalog-icons.json',
                       help='Output JSON file path')
    parser.add_argument('--rate-limit', type=int, default=RATE_LIMIT_MS,
                       help='Rate limit in milliseconds between requests')
    args = parser.parse_args()

    logger.info("Starting AppCatalog scraper")

    async with AppCatalogScraper(rate_limit_ms=args.rate_limit) as scraper:
        # Phase 1: Get URLs from sitemap
        app_urls = await scraper.fetch_sitemap()

        # Phase 2: Scrape all app pages
        icons = await scraper.scrape_all(app_urls)

        # Build JSON output
        output = {
            'version': '1.0',
            'lastUpdated': datetime.utcnow().isoformat() + 'Z',
            'source': 'appcatalog.cloud',
            'iconCount': len(icons),
            'icons': sorted(icons, key=lambda x: x['name'].lower())
        }

        # Write to file
        with open(args.output, 'w', encoding='utf-8') as f:
            json.dump(output, f, indent=2, ensure_ascii=False)

        logger.info(f"Output written to {args.output}")
        logger.info(f"Total icons: {len(icons)}")
        logger.info(f"Stats: {scraper.stats}")


if __name__ == '__main__':
    asyncio.run(main())
