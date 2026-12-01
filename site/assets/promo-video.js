// Play the home page promo video while it is on screen and pause it when it leaves.
// Visitors who prefer reduced motion keep the poster and the native controls.
const video = document.querySelector('[data-promo-video]');
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)');

if (video && 'IntersectionObserver' in window) {
  const observer = new IntersectionObserver(([entry]) => {
    if (entry.isIntersecting && !reducedMotion.matches) video.play().catch(() => {});
    else video.pause();
  }, { threshold: 0.5 });
  observer.observe(video);
}
