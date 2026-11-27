close all; clear; clc;

%% 3.1 Build the discrete-time test system
% Transfer function of the discrete time Chebycheff band pass filter
N = 2; % Order of filter
Rp = 3; % Passband ripple in dB
wn = [0.3 0.6]; % Normalized pass band frequencies
[num, den] = cheby2(N, Rp, wn, "bandpass");  

% Calculate the discrete impulse response of F_0(z)
sys = tf(num, den, 1);  
[h, t] = impulse(sys);  

figure;
plot(t, h, 'LineWidth', 1.5);
title('Impulse response of Chebycheff band pass filter');
xlabel('Time (s)');
ylabel('Magnitude');
grid on;

% Truncate the impulse response (exact model to estimate)
G0 = h(1:38); 

%% 3.2 Generate the excitation and output signals 
Ne = 20 * length(G0);
Nv = Ne;

% Unit standard deviation normally distributed sequences
u_0e = randn(Ne, 1); % Estimation input
u_0v = randn(Nv, 1); % Validation input

% Compute the exact output sequences
y_0e = filter(G0, 1, u_0e); 
y_0v = filter(G0, 1, u_0v); 

%% 3.3 - 3.4 Estimation and Model Selection (SNR = 6 dB)
SNR1_dB = 6; 
SNR1_linear = 10^(SNR1_dB/10);

% Calculate noise variance
Pn_y0e1 = var(y_0e) / SNR1_linear; 
Pn_y0v1 = var(y_0v) / SNR1_linear; 

% Add noise
ye1 = y_0e + sqrt(Pn_y0e1) * randn(size(y_0e)); 
yv1 = y_0v + sqrt(Pn_y0v1) * randn(size(y_0v)); 

n_max = 100; 
V_LS1 = zeros(n_max, 1); 
V_val_LS1 = zeros(n_max, 1);

% Evaluate cost functions for varying n
for n = 1:n_max
    Hn = toeplitz(u_0e, [u_0e(1), zeros(1, n-1)]); 
    Hv = toeplitz(u_0v, [u_0v(1), zeros(1, n-1)]); 
    
    theta_LS = Hn \ ye1; 
    
    V_LS1(n) = (1 / (Ne * Pn_y0e1)) * norm(ye1 - Hn * theta_LS)^2; 
    V_val_LS1(n) = (1 / (Ne * Pn_y0v1)) * norm(yv1 - Hv * theta_LS)^2;
end

% Calculate AIC
V_AIC1 = V_LS1 .* (1 + ((2/Ne) * (1:n_max)'));

% Find Optimal Model Orders
[min_V_LS1, n_opt_LS1] = min(V_LS1);
[min_V_val1, n_opt_val1] = min(V_val_LS1);
[min_V_AIC1, n_opt_AIC1] = min(V_AIC1);

% Plotting results for 6 dB
figure;
plot(1:n_max, V_LS1, 'b', 'LineWidth', 1.5); hold on;
plot(1:n_max, V_val_LS1, 'r', 'LineWidth', 1.5);
plot(1:n_max, V_AIC1, 'g', 'LineWidth', 1.5);

% Mark optimal points
plot(n_opt_LS1, min_V_LS1, 'b*', 'MarkerSize', 10, 'LineWidth', 1.5);
plot(n_opt_val1, min_V_val1, 'ro', 'MarkerSize', 8, 'LineWidth', 1.5);
plot(n_opt_AIC1, min_V_AIC1, 'gs', 'MarkerSize', 8, 'LineWidth', 1.5);

title(['Model Order Selection (SNR = ', num2str(SNR1_dB), ' dB)']);
xlabel('Model Order (n)');
ylabel('Cost Function Value');
legend('V_{LS}', 'V_{val}', 'V_{AIC}', ...
    ['Optimal n (LS) = ', num2str(n_opt_LS1)], ...
    ['Optimal n (Val) = ', num2str(n_opt_val1)], ...
    ['Optimal n (AIC) = ', num2str(n_opt_AIC1)]);
grid on;

%% 3.5 Effects of SNR and Bandwidth (SNR = 26 dB)
SNR2_dB = 26; 
SNR2_linear = 10^(SNR2_dB/10);

% Calculate new noise variance
Pn_y0e2 = var(y_0e) / SNR2_linear; 
Pn_y0v2 = var(y_0v) / SNR2_linear; 

% Add new noise
ye2 = y_0e + sqrt(Pn_y0e2) * randn(size(y_0e)); 
yv2 = y_0v + sqrt(Pn_y0v2) * randn(size(y_0v)); 

V_LS2 = zeros(n_max, 1); 
V_val_LS2 = zeros(n_max, 1);

% Evaluate cost functions for varying n
for n = 1:n_max
    Hn = toeplitz(u_0e, [u_0e(1), zeros(1, n-1)]); 
    Hv = toeplitz(u_0v, [u_0v(1), zeros(1, n-1)]); 
    
    theta_LS = Hn \ ye2; 
    
    V_LS2(n) = (1 / (Ne * Pn_y0e2)) * norm(ye2 - Hn * theta_LS)^2; 
    V_val_LS2(n) = (1 / (Ne * Pn_y0v2)) * norm(yv2 - Hv * theta_LS)^2;
end

% Calculate AIC
V_AIC2 = V_LS2 .* (1 + ((2/Ne) * (1:n_max)'));

% Find Optimal Model Orders
[min_V_LS2, n_opt_LS2] = min(V_LS2);
[min_V_val2, n_opt_val2] = min(V_val_LS2);
[min_V_AIC2, n_opt_AIC2] = min(V_AIC2);

% Plotting results for 26 dB
figure;
plot(1:n_max, V_LS2, 'b', 'LineWidth', 1.5); hold on;
plot(1:n_max, V_val_LS2, 'r', 'LineWidth', 1.5);
plot(1:n_max, V_AIC2, 'g', 'LineWidth', 1.5);

% Mark optimal points
plot(n_opt_LS2, min_V_LS2, 'b*', 'MarkerSize', 10, 'LineWidth', 1.5);
plot(n_opt_val2, min_V_val2, 'ro', 'MarkerSize', 8, 'LineWidth', 1.5);
plot(n_opt_AIC2, min_V_AIC2, 'gs', 'MarkerSize', 8, 'LineWidth', 1.5);

title(['Model Order Selection (SNR = ', num2str(SNR2_dB), ' dB)']);
xlabel('Model Order (n)');
ylabel('Cost Function Value');
legend('V_{LS}', 'V_{val}', 'V_{AIC}', ...
    ['Optimal n (LS) = ', num2str(n_opt_LS2)], ...
    ['Optimal n (Val) = ', num2str(n_opt_val2)], ...
    ['Optimal n (AIC) = ', num2str(n_opt_AIC2)]);
grid on;


%% 3.5.2 Decrease the bandwidth of the original system
% The original passband was [0.3 0.6] (bandwidth = 0.3)
% We decrease it to [0.4 0.5] (bandwidth = 0.1)
wn_narrow = [0.4 0.5]; 
[num_narrow, den_narrow] = cheby2(N, Rp, wn_narrow, "bandpass");  
sys_narrow = tf(num_narrow, den_narrow, 1);  
[h_narrow, t_narrow] = impulse(sys_narrow);  

% Truncate to an appropriate length. 
% Note: A narrower bandwidth yields a longer impulse response in time!
G0_narrow = h_narrow(1:min(length(h_narrow), 100)); 

% Compute new exact output sequences 
y_0e_narrow = filter(G0_narrow, 1, u_0e); 
y_0v_narrow = filter(G0_narrow, 1, u_0v); 

% Maintain SNR at 6 dB to isolate the effect of the bandwidth change
SNR_dB_narrow = 6; 
SNR_linear_narrow = 10^(SNR_dB_narrow/10);

% Calculate noise variance for the new outputs
Pn_y0e_n = var(y_0e_narrow) / SNR_linear_narrow; 
Pn_y0v_n = var(y_0v_narrow) / SNR_linear_narrow; 

% Add noise
ye_narrow = y_0e_narrow + sqrt(Pn_y0e_n) * randn(size(y_0e_narrow)); 
yv_narrow = y_0v_narrow + sqrt(Pn_y0v_n) * randn(size(y_0v_narrow)); 

V_LS_narrow = zeros(n_max, 1); 
V_val_LS_narrow = zeros(n_max, 1);

% Evaluate cost functions for varying n
for n = 1:n_max
    Hn = toeplitz(u_0e, [u_0e(1), zeros(1, n-1)]); 
    Hv = toeplitz(u_0v, [u_0v(1), zeros(1, n-1)]); 
    
    theta_LS_narrow = Hn \ ye_narrow; 
    
    V_LS_narrow(n) = (1 / (Ne * Pn_y0e_n)) * norm(ye_narrow - Hn * theta_LS_narrow)^2; 
    V_val_LS_narrow(n) = (1 / (Ne * Pn_y0v_n)) * norm(yv_narrow - Hv * theta_LS_narrow)^2;
end

% Calculate AIC
V_AIC_narrow = V_LS_narrow .* (1 + ((2/Ne) * (1:n_max)'));

% Find Optimal Model Orders
[min_V_LS_n, n_opt_LS_n] = min(V_LS_narrow);
[min_V_val_n, n_opt_val_n] = min(V_val_LS_narrow);
[min_V_AIC_n, n_opt_AIC_n] = min(V_AIC_narrow);

% Plotting results for Decreased Bandwidth
figure;
plot(1:n_max, V_LS_narrow, 'b', 'LineWidth', 1.5); hold on;
plot(1:n_max, V_val_LS_narrow, 'r', 'LineWidth', 1.5);
plot(1:n_max, V_AIC_narrow, 'g', 'LineWidth', 1.5);

% Mark optimal points
plot(n_opt_LS_n, min_V_LS_n, 'b*', 'MarkerSize', 10, 'LineWidth', 1.5);
plot(n_opt_val_n, min_V_val_n, 'ro', 'MarkerSize', 8, 'LineWidth', 1.5);
plot(n_opt_AIC_n, min_V_AIC_n, 'gs', 'MarkerSize', 8, 'LineWidth', 1.5);

title(['Model Order Selection (Decreased Bandwidth, SNR = ', num2str(SNR_dB_narrow), ' dB)']);
xlabel('Model Order (n)');
ylabel('Cost Function Value');
legend('V_{LS}', 'V_{val}', 'V_{AIC}', ...
    ['Optimal n (LS) = ', num2str(n_opt_LS_n)], ...
    ['Optimal n (Val) = ', num2str(n_opt_val_n)], ...
    ['Optimal n (AIC) = ', num2str(n_opt_AIC_n)]);
grid on;


%% 3.6 Determine the robustness of the model order estimation (Monte Carlo)
N_runs = 100;
n_max = 100;

% Pre-allocate arrays to store optimal orders
opt_LS_6dB = zeros(N_runs, 1);
opt_val_6dB = zeros(N_runs, 1);
opt_AIC_6dB = zeros(N_runs, 1);

opt_LS_26dB = zeros(N_runs, 1);
opt_val_26dB = zeros(N_runs, 1);
opt_AIC_26dB = zeros(N_runs, 1);

% OPTIMIZATION: Pre-compute the full max-order Toeplitz matrices
% We can just slice these inside the loop (e.g., Hn_max(:, 1:n)) to save massive computation time.
Hn_max = toeplitz(u_0e, [u_0e(1), zeros(1, n_max-1)]);
Hv_max = toeplitz(u_0v, [u_0v(1), zeros(1, n_max-1)]);

disp('Running 100 Monte Carlo simulations... This may take a moment.');

for run = 1:N_runs
    % --- 6 dB SNR Scenario ---
    % Generate new noise sets for this iteration [cite: 108]
    ye_6dB = y_0e + sqrt(Pn_y0e1) * randn(size(y_0e));
    yv_6dB = y_0v + sqrt(Pn_y0v1) * randn(size(y_0v));
    
    V_LS_run = zeros(n_max, 1);
    V_val_run = zeros(n_max, 1);
    
    for n = 1:n_max
        Hn = Hn_max(:, 1:n);
        Hv = Hv_max(:, 1:n);
        
        theta_LS = Hn \ ye_6dB;
        
        V_LS_run(n) = (1 / (Ne * Pn_y0e1)) * norm(ye_6dB - Hn * theta_LS)^2;
        V_val_run(n) = (1 / (Ne * Pn_y0v1)) * norm(yv_6dB - Hv * theta_LS)^2;
    end
    
    V_AIC_run = V_LS_run .* (1 + ((2/Ne) * (1:n_max)')); 
    
    % Save the position (index) of the minimum value for 6 dB [cite: 110, 111]
    [~, opt_LS_6dB(run)] = min(V_LS_run);
    [~, opt_val_6dB(run)] = min(V_val_run);
    [~, opt_AIC_6dB(run)] = min(V_AIC_run);
    
    % --- 26 dB SNR Scenario ---
    % Generate new noise sets for this iteration
    ye_26dB = y_0e + sqrt(Pn_y0e2) * randn(size(y_0e));
    yv_26dB = y_0v + sqrt(Pn_y0v2) * randn(size(y_0v));
    
    V_LS_run2 = zeros(n_max, 1);
    V_val_run2 = zeros(n_max, 1);
    
    for n = 1:n_max
        Hn = Hn_max(:, 1:n);
        Hv = Hv_max(:, 1:n);
        
        theta_LS2 = Hn \ ye_26dB;
        
        V_LS_run2(n) = (1 / (Ne * Pn_y0e2)) * norm(ye_26dB - Hn * theta_LS2)^2;
        V_val_run2(n) = (1 / (Ne * Pn_y0v2)) * norm(yv_26dB - Hv * theta_LS2)^2;
    end
    
    V_AIC_run2 = V_LS_run2 .* (1 + ((2/Ne) * (1:n_max)'));
    
    % Save the position (index) of the minimum value for 26 dB
    [~, opt_LS_26dB(run)] = min(V_LS_run2);
    [~, opt_val_26dB(run)] = min(V_val_run2);
    [~, opt_AIC_26dB(run)] = min(V_AIC_run2);
end

disp('Simulations complete. Plotting histograms...');

%% Plotting Histograms
bins = 1:100; % 100 classes of unity width [cite: 112, 113]

% --- Figure for 6 dB ---
figure;
subplot(3, 1, 1);
histogram(opt_LS_6dB, bins, 'FaceColor', 'b');
title('Histogram of Estimated Model Order (V_{LS}) - SNR 6 dB');
ylabel('Frequency');

subplot(3, 1, 2);
histogram(opt_val_6dB, bins, 'FaceColor', 'r');
title('Histogram of Estimated Model Order (V_{val}) - SNR 6 dB');
ylabel('Frequency');

subplot(3, 1, 3);
histogram(opt_AIC_6dB, bins, 'FaceColor', 'g');
title('Histogram of Estimated Model Order (V_{AIC}) - SNR 6 dB');
xlabel('Model Order n');
ylabel('Frequency');

% --- Figure for 26 dB ---
figure;
subplot(3, 1, 1);
histogram(opt_LS_26dB, bins, 'FaceColor', 'b');
title('Histogram of Estimated Model Order (V_{LS}) - SNR 26 dB');
ylabel('Frequency');

subplot(3, 1, 2);
histogram(opt_val_26dB, bins, 'FaceColor', 'r');
title('Histogram of Estimated Model Order (V_{val}) - SNR 26 dB');
ylabel('Frequency');

subplot(3, 1, 3);
histogram(opt_AIC_26dB, bins, 'FaceColor', 'g');
title('Histogram of Estimated Model Order (V_{AIC}) - SNR 26 dB');
xlabel('Model Order n');
ylabel('Frequency');