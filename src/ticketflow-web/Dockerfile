FROM node:22-alpine AS build
ARG ANGULAR_CONFIG=production
WORKDIR /app
COPY src/ticketflow-web/package*.json ./
RUN npm install --no-audit --no-fund
COPY src/ticketflow-web/ ./
RUN npx ng build --configuration=${ANGULAR_CONFIG}

FROM nginx:1.27-alpine AS runtime
COPY src/ticketflow-web/nginx.spa.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist/ticketflow-web/browser /usr/share/nginx/html
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]
