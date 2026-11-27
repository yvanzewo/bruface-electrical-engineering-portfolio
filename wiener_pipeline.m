function results = wiener_pipeline(img, params)
% WIENER_PIPELINE  Moteur de simulation : flou de mouvement + Wiener.
%
%   results = wiener_pipeline(img, params)
%
%   ENTRÉES
%   -------
%   img    : image double [H x W] (niveaux de gris) ou [H x W x 3] (RGB)
%            valeurs dans [0, 255]
%
%   params : structure avec les champs suivants
%     .a        double   vitesse horizontale du flou         (défaut : 0.0001)
%     .b        double   vitesse verticale  du flou          (défaut : 0.1)
%     .T        double   temps d'exposition                  (défaut : 1.0)
%     .sigma    double   écart-type du bruit additif         (défaut : 0.05)
%     .K        double   ratio bruit/signal pour Wiener      (défaut : auto)
%     .autoK    logical  true → K calculé automatiquement    (défaut : true)
%
%   SORTIES
%   -------
%   results : structure avec les champs
%     .blurred    double [H x W (x3)]   image dégradée (flou + bruit), clippée [0,255]
%     .wiener     double [H x W (x3)]   image restaurée par filtre de Wiener
%     .inverse    double [H x W (x3)]   image restaurée par filtre inverse
%     .K_eff      double                valeur de K effectivement utilisée
%     .H          complex [H x W]       PSF dans le domaine fréquentiel
%     .metrics    struct                métriques (voir ci-dessous)
%
%   results.metrics :
%     .mse_blur   double   MSE  image dégradée  vs originale
%     .mse_wien   double   MSE  Wiener          vs originale
%     .mse_inv    double   MSE  filtre inverse  vs originale
%     .psnr_blur  double   PSNR image dégradée  (dB)
%     .psnr_wien  double   PSNR Wiener          (dB)
%     .psnr_inv   double   PSNR filtre inverse  (dB)
%     .ssim_wien  double   SSIM Wiener          (Wang 2004)
%     .ssim_inv   double   SSIM filtre inverse  (Wang 2004)
%
%   EXEMPLE MINIMAL
%   ---------------
%       img = double(imread('cameraman.tif'));
%       p.a = 0.0001; p.b = 0.1; p.T = 1.0;
%       p.sigma = 0.05; p.autoK = true;
%       r = wiener_pipeline(img, p);
%       figure; imshow(uint8(r.wiener));
%       fprintf('PSNR Wiener = %.2f dB\n', r.metrics.psnr_wien);
%
%   MODIFIER LES PARAMÈTRES
%   -----------------------
%   Il suffit de changer les valeurs de la structure params avant l'appel.
%   La fonction est totalement indépendante du GUI.
%
%   RÉFÉRENCE
%   ---------
%   Wang, Z. et al. (2004). Image quality assessment: from error visibility
%   to structural similarity. IEEE Trans. Image Process., 13(4), 600-612.

    %% ── Paramètres par défaut ─────────────────────────────────────────
    params = set_defaults(params);

    img = double(img);
    [n, m, nChannels] = size(img);
    isColor = (nChannels == 3);

    %% ══════════════════════════════════════════════════════════════════
    %% ÉTAPE 1 — Construction de la PSF H(u,v)
    %% ══════════════════════════════════════════════════════════════════
    %
    %  Modèle de flou de mouvement (Gonzalez & Woods, 2004) :
    %
    %           1
    %  H(u,v) = ─── · sin(π·φ·T) · exp(−j·π·φ·T)
    %          π·φ
    %
    %  avec φ = u·a + v·b  (coordonnées centrées).
    %  Cas limite φ→0 : H = T  (par développement de Taylor).
    %
    H = build_PSF(n, m, params.a, params.b, params.T);

    %% ── Seuil pour le filtre inverse (commun à tous les canaux) ───────
    thr = 1e-3 * max(abs(H(:)));

    %% ══════════════════════════════════════════════════════════════════
    %% ÉTAPE 2 — Dégradation + restauration canal par canal
    %% ══════════════════════════════════════════════════════════════════
    blurred = zeros(n, m, nChannels);
    rec_wf  = zeros(n, m, nChannels);
    rec_inv = zeros(n, m, nChannels);
    K_eff   = 0;

    for ch = 1:nChannels
        imgCh = img(:,:,ch);

        %% ── 2a : Dégradation ─────────────────────────────────────────
        %
        %  G(u,v) = H(u,v)·F(u,v) + N(u,v)
        %
        %  En spatial : g = IFFT{ H·FFT{f} } + n
        %
        noise  = params.sigma * randn(n, m);
        F_freq = fft2(imgCh);
        G_freq = F_freq .* H + fft2(noise);

        %  Clipping [0, 255] → PSNR cohérent avec l'image originale 8 bits
        blurred(:,:,ch) = max(0, min(255, real(ifft2(G_freq))));

        %% ── 2b : Calcul de K (automatique ou manuel) ─────────────────
        %
        %  Auto-K : K = σ_n² / σ_f²   (estimé sur l'image dégradée)
        %
        if params.autoK
            K_eff = (params.sigma^2) / max(var(blurred(:,:,ch), 0, 'all'), eps);
        else
            K_eff = params.K;
        end

        %% ── 2c : Filtre de Wiener ────────────────────────────────────
        %
        %  W(u,v) = H*(u,v) / ( |H(u,v)|² + K )
        %
        %  Dérivation : minimise E[|S - W·G|²] → principe d'orthogonalité
        %  → équation de Wiener-Hopf → solution fréquentielle ci-dessus.
        %
        W = conj(H) ./ (abs(H).^2 + K_eff);
        rec_wf(:,:,ch) = max(0, min(255, real(ifft2(G_freq .* W))));

        %% ── 2d : Filtre inverse (référence) ──────────────────────────
        %
        %  Inv(u,v) = 1 / H(u,v)  (sauf si |H| < seuil → div par 0)
        %
        inv_H = ones(n, m);
        safe  = abs(H) >= thr;
        inv_H(safe) = 1 ./ H(safe);
        rec_inv(:,:,ch) = max(0, min(255, real(ifft2(G_freq .* inv_H))));
    end

    %% ══════════════════════════════════════════════════════════════════
    %% ÉTAPE 3 — Métriques (calculées en niveaux de gris)
    %% ══════════════════════════════════════════════════════════════════
    if isColor
        toGray = @(x) 0.2989*x(:,:,1) + 0.5870*x(:,:,2) + 0.1140*x(:,:,3);
        imgG      = toGray(img);
        blurredG  = toGray(blurred);
        rec_wfG   = toGray(rec_wf);
        rec_invG  = toGray(rec_inv);
    else
        imgG     = img(:,:,1);
        blurredG = blurred(:,:,1);
        rec_wfG  = rec_wf(:,:,1);
        rec_invG = rec_inv(:,:,1);
    end

    mse_blur = compute_mse(imgG, blurredG);
    mse_wien = compute_mse(imgG, rec_wfG);
    mse_inv  = compute_mse(imgG, rec_invG);

    %% ══════════════════════════════════════════════════════════════════
    %% SORTIE
    %% ══════════════════════════════════════════════════════════════════
    results.blurred = blurred;
    results.wiener  = rec_wf;
    results.inverse = rec_inv;
    results.K_eff   = K_eff;
    results.H       = H;

    results.metrics.mse_blur  = mse_blur;
    results.metrics.mse_wien  = mse_wien;
    results.metrics.mse_inv   = mse_inv;
    results.metrics.psnr_blur = mse_to_psnr(mse_blur);
    results.metrics.psnr_wien = mse_to_psnr(mse_wien);
    results.metrics.psnr_inv  = mse_to_psnr(mse_inv);
    results.metrics.ssim_wien = ssim_local(imgG, rec_wfG);
    results.metrics.ssim_inv  = ssim_local(imgG, rec_invG);
end


%% ════════════════════════════════════════════════════════════════════════
%% FONCTIONS INTERNES
%% ════════════════════════════════════════════════════════════════════════

function params = set_defaults(params)
% SET_DEFAULTS  Remplace les champs absents par leurs valeurs par défaut.
    if ~isfield(params,'a'),     params.a     = 0.0001;  end
    if ~isfield(params,'b'),     params.b     = 0.1;     end
    if ~isfield(params,'T'),     params.T     = 1.0;     end
    if ~isfield(params,'sigma'), params.sigma = 0.05;    end
    if ~isfield(params,'autoK'), params.autoK = true;    end
    if ~isfield(params,'K'),     params.K     = 0.005;   end
end


function H = build_PSF(n, m, a, b, T)
% BUILD_PSF  Construit la PSF de flou de mouvement dans le domaine fréquentiel.
%
%  Modèle (Gonzalez & Woods 2004, éq. corrigée) :
%
%             sin(π·φ·T)
%  H(u,v) = ──────────── · exp(−j·π·φ·T)    si φ ≠ 0
%               π·φ
%
%           T                                si φ = 0
%
%  avec φ(u,v) = u_c·a + v_c·b
%       u_c, v_c = coordonnées fréquentielles centrées (non normalisées).
%
%  ifftshift() replace l'origine fréquentielle au coin (0,0) pour fft2().

    [V, U] = meshgrid(0:m-1, 0:n-1);     % indices entiers [0..n-1] x [0..m-1]
    Uc = U - floor(n/2);                  % centrage : −floor(n/2) … ceil(n/2)−1
    Vc = V - floor(m/2);

    phi = Uc * a + Vc * b;                % φ(u,v)

    H = zeros(n, m);
    near_zero = abs(phi) < 1e-10;

    H(near_zero)  = T;
    H(~near_zero) = (1 ./ (pi * phi(~near_zero))) ...
                    .* sin(pi * phi(~near_zero) * T) ...
                    .* exp(-1j * pi * phi(~near_zero) * T);

    H = ifftshift(H);                     % origine → coin pour fft2()
end


function mse = compute_mse(ref, x)
% COMPUTE_MSE  MSE pixel-à-pixel entre deux images double [0,255].
    mse = mean((ref(:) - x(:)).^2);
end


function p = mse_to_psnr(mse)
% MSE_TO_PSNR  Convertit un MSE en PSNR (dB), plage dynamique 255.
    p = 10 * log10(255^2 / max(mse, eps));
end


function s = ssim_local(ref, x)
% SSIM_LOCAL  SSIM complet à fenêtre gaussienne (Wang et al. 2004).
%
%  Formule à 3 composantes :
%
%         (2·μx·μy + C1)(2·σx·σy + C2)(σxy + C3)
%  SSIM = ─────────────────────────────────────────────────
%         (μx²+μy²+C1)(σx²+σy²+C2)(σx·σy + C3)
%
%  Les statistiques sont LOCALES : calculées sur une fenêtre gaussienne
%  11×11 (σ_win=1.5), puis moyennées sur toute l'image.
%
%  Constantes standard (image 8 bits) :
%    C1 = (K1·L)² avec K1=0.01, L=255  → stabilise la luminance
%    C2 = (K2·L)² avec K2=0.03, L=255  → stabilise le contraste
%    C3 = C2/2                          → stabilise la structure

    ref = double(ref);
    x   = double(x);

    C1 = (0.01 * 255)^2;
    C2 = (0.03 * 255)^2;
    C3 = C2 / 2;

    win = fspecial('gaussian', [11 11], 1.5);   % fenêtre Wang 2004

    % ── Moyennes locales ─────────────────────────────────────────────
    mu_x  = imfilter(ref, win, 'replicate');
    mu_y  = imfilter(x,   win, 'replicate');

    mu_x2 = mu_x .* mu_x;
    mu_y2 = mu_y .* mu_y;
    mu_xy = mu_x .* mu_y;

    % ── Variances et covariance locales ──────────────────────────────
    %  Identité : Var(X) = E[X²] − E[X]²  appliquée localement via filtre
    sig_x2 = imfilter(ref.*ref, win, 'replicate') - mu_x2;
    sig_y2 = imfilter(x.*x,     win, 'replicate') - mu_y2;
    sig_xy = imfilter(ref.*x,   win, 'replicate') - mu_xy;

    sig_x = sqrt(max(sig_x2, 0));
    sig_y = sqrt(max(sig_y2, 0));

    % ── Cartes locales l(x,y), c(x,y), s(x,y) ───────────────────────
    l_map = (2*mu_xy         + C1) ./ (mu_x2 + mu_y2         + C1);
    c_map = (2*sig_x.*sig_y  + C2) ./ (sig_x2 + sig_y2       + C2);
    s_map = (sig_xy          + C3) ./ (sig_x.*sig_y           + C3);

    ssim_map = l_map .* c_map .* s_map;
    s = mean(ssim_map(:));
end
